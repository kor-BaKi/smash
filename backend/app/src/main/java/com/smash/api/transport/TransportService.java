package com.smash.api.transport;

import com.smash.domain.user.DistinctNames;
import java.util.Map;
import java.util.LinkedHashMap;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.transport.TaxiSettlementRepository;
import com.smash.domain.transport.TransportGroup;
import com.smash.domain.transport.TransportGroupRepository;
import com.smash.domain.transport.TransportMember;
import com.smash.domain.transport.TransportMemberRepository;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Service
@RequiredArgsConstructor
public class TransportService {

    private final TransportGroupRepository transportGroupRepository;
    private final TransportMemberRepository transportMemberRepository;
    private final ActivityRepository activityRepository;
    private final UserRepository userRepository;
    private final TaxiSettlementRepository taxiSettlementRepository;
    private final TransportPushService pushService;

    /** 정산이 등록된 호차가 있어 재배정과 초기화를 막을 때의 응답 (409) */
    static final String SETTLEMENT_EXISTS_CODE = "SETTLEMENT_EXISTS";
    static final String SETTLEMENT_EXISTS_MESSAGE =
            "정산이 등록된 호차가 있어서 바꿀 수 없어요. 결제자가 정산을 삭제한 뒤에 바꿀 수 있어요.";


    // 택시 그룹 배정 (ADMIN)
    // 그룹 삭제 → 멤버 삭제 → 새 그룹 생성 → 새 멤버 생성이 전부 성공하거나 전부 실패해야 함
    // 중간에 실패하면 자동 롤백
    @Transactional
    public List<TransportGroupResponse> assign(
            Long activityId,
            TransportGroupRequest request
    ) {
        // 호차를 쓰기 잠금으로 가장 먼저 읽고, 정산이 있으면 아무것도 지우기 전에 거절한다
        List<TransportGroup> existing =         // 이 활동의 기존 그룹 목록을 가져옴 -> [1호차, 2호차]
                transportGroupRepository.findByActivityIdForUpdate(activityId);
        rejectIfSettlementExists(existing);
        Activity activity = getActivity(activityId);

        Map<Long, Integer> before = pushService.riderNumbers(activityId); // 지우기 전의 배정 (알림 비교용)

        // 기존 배정 초기화
        for (TransportGroup group : existing) {    // 2. 각 그룹의 탑승자(자식)를 먼저 삭제
            // 1호차 탑승자 삭제 → 2호차 탑승자 삭제
            transportMemberRepository.deleteByTransportGroup(group);
        }
        // 3. 그룹(부모) 삭제
        // 자식이 없어졌으니 이제 안전하게 삭제 가능
        transportGroupRepository.deleteByActivity(activity);

        // 새로 배정
            int groupNumber = 1;
            for (TransportGroupRequest.Group groupRequest : request.getGroups()) {

                // TransportGroup 저장
                final TransportGroup savedGroup = transportGroupRepository.save(
                        TransportGroup.builder()
                                .activity(activity)
                                .groupNumber(groupNumber)
                                .build()
                );
                groupNumber++;
                // TransportMember 저장
                for (Long memberId : groupRequest.getMemberIds()) {
                    User user = userRepository.findById(memberId)
                            .orElseThrow(() -> new BusinessException(
                                    "RESOURCE_NOT_FOUND",
                                    "존재하지 않는 부원입니다."
                            ));
                    transportMemberRepository.save(
                            TransportMember.builder()
                                    .transportGroup(savedGroup)
                                    .user(user)
                                    .build()
                    );
                }
        }
        pushService.notifyChanged(activity, before, riderNumbers(request));
        return getGroups(activityId);
    }

    /** 새 배정의 부원별 호차 번호 (요청 순서대로 1호차부터) */
    private static Map<Long, Integer> riderNumbers(TransportGroupRequest request) {
        Map<Long, Integer> result = new LinkedHashMap<>();
        int number = 1;
        for (TransportGroupRequest.Group group : request.getGroups()) {
            for (Long memberId : group.getMemberIds()) {
                result.putIfAbsent(memberId, number);
            }
            number++;
        }
        return result;
    }

    // 택시 그룹 조회
    @Transactional
    public List<TransportGroupResponse> getGroups(Long activityId) {
        Activity activity = getActivity(activityId);
        List<TransportGroup> groups =
                transportGroupRepository.findByActivityOrderByGroupNumber(activity);
        DistinctNames names = DistinctNames.load(userRepository);

        return groups.stream()
                .map(group -> {
                    List<TransportMember> members =
                            transportMemberRepository.findByTransportGroup(group);
                    return TransportGroupResponse.of(group, members, names);
                })
                .toList();
    }

    // 택시 그룹 초기화 (ADMIN)
    // 한 트랜잭션: 호차 잠금과 정산 검사, 멤버와 호차 삭제가 전부 성공하거나 전부 취소된다 (멤버만 지워지는 일이 없다)
    @Transactional
    public void reset(Long activityId) {
        List<TransportGroup> groups =
                transportGroupRepository.findByActivityIdForUpdate(activityId);
        rejectIfSettlementExists(groups);
        Activity activity = getActivity(activityId);
        for (TransportGroup group : groups) {
            transportMemberRepository.deleteByTransportGroup(group);
        }
        transportGroupRepository.deleteByActivity(activity);
    }

    /** 호차 중 하나라도 정산이 있으면 거절한다. 삭제는 이 검사를 통과한 뒤에만 시작한다 */
    private void rejectIfSettlementExists(List<TransportGroup> groups) {
        if (groups.isEmpty()) return;
        if (!taxiSettlementRepository.findByTransportGroupIn(groups).isEmpty()) {
            throw new BusinessException(SETTLEMENT_EXISTS_CODE, SETTLEMENT_EXISTS_MESSAGE);
        }
    }

    private Activity getActivity(Long activityId) {
        return activityRepository.findById(activityId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 활동입니다."
                ));
    }

}
