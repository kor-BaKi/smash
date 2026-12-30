package com.smash.api.transport;

import com.smash.domain.user.DistinctNames;
import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushData;
import com.smash.api.fcm.PushDispatcher;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.transport.*;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.Optional;

@Slf4j
@Service
@RequiredArgsConstructor
public class TaxiSettlementService {

    private final TaxiSettlementRepository settlementRepository;
    private final TaxiSettlementPaymentRepository paymentRepository;
    private final TransportGroupRepository transportGroupRepository;
    private final TransportMemberRepository transportMemberRepository;
    private final ActivityRepository activityRepository;
    private final UserRepository userRepository;
    private final FcmService fcmService;
    private final PushDispatcher dispatcher;

    // 정산 생성
    @Transactional
    public TaxiSettlementResponse create(
            Long activityId, Long groupId,
            TaxiSettlementRequest request, Long payerId
    ) {
        // 호차를 가장 먼저 쓰기 잠금으로 읽는다: 같은 활동의 호차 재배정과 초기화는 이 잠금이 풀릴 때까지 기다리고,
        // 이미 끝났다면 호차가 없어져 아래에서 404가 된다. 잠금 읽기로 시작하므로 이후 읽기는 먼저 끝난 정산 등록도 본다
        Optional<TransportGroup> lockedGroup = transportGroupRepository.findByIdForUpdate(groupId);

        Activity activity = activityRepository.findById(activityId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 활동입니다."));

        TransportGroup group = lockedGroup
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 호차입니다."));

        // 경로의 활동과 호차의 활동이 같아야 한다 (다르면 없는 호차와 같게 404)
        if (group.getActivity() == null
                || !Objects.equals(group.getActivity().getId(), activityId)) {
            throw new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 호차입니다.");
        }

        User payer = userRepository.findById(payerId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."));

        if (!transportMemberRepository.existsByTransportGroupAndUserId(group, payerId)) {
            throw new BusinessException("FORBIDDEN", "해당 호차 멤버만 정산을 생성할 수 있습니다.");
        }

        // 이미 정산이 있으면 예외 처리
        if (settlementRepository.findByTransportGroup(group).isPresent()) {
            throw new BusinessException("ALREADY_EXISTS", "이미 정산이 등록되어 있습니다.");
        }

        // 입력 검증 (멤버와 중복 검사 뒤: 먼저 권한과 중복을 알리고, 그다음 값의 오류를 알린다)
        SettlementPolicy.Validated input = SettlementPolicy.validate(
                request.getTotalAmount(), request.getAccountBank(), request.getAccountNumber());

        // 탑승자 수로 1인당 금액 계산
        List<TransportMember> members =
                transportMemberRepository.findByTransportGroup(group);

        if (members.isEmpty()) {
            throw new BusinessException("INVALID_REQUEST", "호차에 탑승자가 없습니다.");
        }

        int amountPerPerson = input.totalAmount() / members.size();

        TaxiSettlement settlement;
        try {
            settlement = settlementRepository.save(
                    TaxiSettlement.builder()
                            .transportGroup(group)
                            .activity(activity)
                            .payer(payer)
                            .totalAmount(input.totalAmount())
                            .amountPerPerson(amountPerPerson)
                            .accountBank(input.bank())
                            .accountNumber(input.account())
                            .build()
            );
        } catch (DataIntegrityViolationException e) {
            throw new BusinessException("ALREADY_EXISTS", "이미 정산이 등록되어 있습니다.");
        }

        // 결제자 제외 동승자 납부 현황 생성
        for (TransportMember member : members) {
            if (!member.getUser().getId().equals(payerId)) {
                paymentRepository.save(
                        TaxiSettlementPayment.builder()
                                .settlement(settlement).user(member.getUser()).build()
                );
            }
        }

        List<TaxiSettlementPayment> payments =
                paymentRepository.findBySettlement(settlement);

        if (request.isSendNotification()) {
            List<Long> riderIds = members.stream()
                    .map(member -> member.getUser().getId())
                    .filter(id -> !id.equals(payerId))
                    .toList();
            requestSettlementPush(settlement.getId(), activityId, groupId, riderIds);
        }

        return TaxiSettlementResponse.of(settlement, payments, DistinctNames.load(userRepository));
    }

    // 정산 요청 알림. 커밋된 뒤에 요청과 따로 보낸다: 정산이 저장되지 않으면 가지 않고, 알림이 실패해도 정산은 남는다.
    // 다른 스레드에는 id만 넘기고 금액과 결제자 이름은 보낼 때 다시 읽는다
    private void requestSettlementPush(Long settlementId, Long activityId, Long groupId, List<Long> riderIds) {
        dispatcher.dispatch("정산 요청 알림 settlementId=" + settlementId,
                () -> sendSettlementPush(settlementId, activityId, groupId, riderIds));
    }

    private void sendSettlementPush(Long settlementId, Long activityId, Long groupId, List<Long> riderIds) {
        TaxiSettlement settlement = settlementRepository.findById(settlementId).orElse(null);
        if (settlement == null) {
            return; // 기다리는 사이에 결제자가 정산을 지웠다
        }
        User payer = userRepository.findById(settlement.getPayer().getId()).orElseThrow();
        String body = settlementMessage(settlement.getAmountPerPerson(), payer.getName());
        for (Long riderId : riderIds) {
            if (Thread.currentThread().isInterrupted()) {
                log.warn("서버 종료로 정산 요청 알림을 멈춥니다: settlementId={}", settlementId);
                break;
            }
            // 한 명이 실패해도 나머지에게는 계속 보낸다
            try {
                fcmService.sendSettlementNotification(
                        riderId, "택시비 정산 요청", body, PushData.settlement(activityId, groupId));
            } catch (Exception e) {
                // 예외 메시지에는 이름이나 기기 토큰이 섞일 수 있어 종류만 남긴다
                log.warn("정산 요청 알림 전송 실패: userId={}, settlementId={}, 오류={}",
                        riderId, settlementId, e.getClass().getSimpleName());
            }
        }
    }

    // 정산 요청 알림 본문 예: "6,500원을 김결제님께 송금해 주세요."
    // 서버 기본 로케일과 무관하게 천 단위 구분자가 ','가 되도록 로케일을 고정한다.
    static String settlementMessage(int amountPerPerson, String payerName) {
        return String.format(Locale.KOREA, "%,d원을 %s님께 송금해 주세요.", amountPerPerson, payerName);
    }

    // 정산 조회
    @Transactional(readOnly = true)
    public TaxiSettlementResponse getSettlement(Long activityId, Long groupId, Long requesterId) {
        TransportGroup group = transportGroupRepository.findById(groupId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 호차입니다."));

        if (!transportMemberRepository.existsByTransportGroupAndUserId(group, requesterId)) {
            throw new BusinessException("FORBIDDEN", "해당 호차 멤버가 아닙니다.");
        }

        TaxiSettlement settlement = settlementRepository
                .findByTransportGroup(group)
                .orElseThrow(() -> new BusinessException(
                        "SETTLEMENT_NOT_FOUND", "정산 정보가 없습니다."));

        List<TaxiSettlementPayment> payments =
                paymentRepository.findBySettlement(settlement);
        return TaxiSettlementResponse.of(settlement, payments, DistinctNames.load(userRepository));
    }

    // 송금 확인을 paid로 바꾼다. 이미 그 값이면 송금한 시각까지 그대로 두고 성공이다.
    // paid가 null이면 옛 앱의 요청이라 지금 값을 뒤집는다 (앱이 모두 바뀌면 지운다).
    // 뒤집기도 겹쳐 누르면 한 번만 바뀐다: 두 요청이 같은 값을 읽었으면 나중 요청은 바꿀 것이 없다.
    // @Transactional이 없다: 읽은 뒤 같은 트랜잭션에서 바꾸면 MariaDB가 1020 오류를 낸다. 바꾸는 것은 한 문장이다
    public void changePayment(Long settlementId, Long userId, Long requesterId, Boolean paid) {
        TaxiSettlement settlement = settlementRepository.findById(settlementId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "정산 정보가 없습니다."));

        // 결제자 본인만 납부 확인 가능 (보안)
        if (!settlement.getPayer().getId().equals(requesterId)) {
            throw new BusinessException(("FORBIDDEN"), "결제자만 납부 확인을 처리할 수 있습니다.");
        }

        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."));

        TaxiSettlementPayment payment = paymentRepository
                .findBySettlementAndUser(settlement, user)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "납부 정보가 없습니다."));

        boolean target = paid != null ? paid : !payment.getIsPaid();
        paymentRepository.changePaid(payment.getId(), target, target ? LocalDateTime.now() : null);
    }

    // 정산 삭제
    @Transactional
    public void delete(Long settlementId, Long requesterId) {
        TaxiSettlement settlement = settlementRepository.findByIdForUpdate(settlementId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "정산 정보가 없습니다."
                ));

        // 결제자 본인만 삭제 가능 (보안)
        if (!settlement.getPayer().getId().equals(requesterId)) {
            throw new BusinessException(("FORBIDDEN"), "결제자만 정산을 삭제할 수 있습니다.");
        }

        paymentRepository.deleteBySettlement(settlement);
        settlementRepository.delete(settlement);
    }
}
