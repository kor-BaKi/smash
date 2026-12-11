package com.smash.api.transport;

import com.smash.api.fcm.FcmService;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.transport.*;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;

import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.*;

/** 정산 등록의 입력 검증, 활동과 호차 일치, 기존 동작(403, 409), 조회의 SETTLEMENT_NOT_FOUND */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class TaxiSettlementSafetyTest {

    @Mock TaxiSettlementRepository settlementRepository;
    @Mock TaxiSettlementPaymentRepository paymentRepository;
    @Mock TransportGroupRepository transportGroupRepository;
    @Mock TransportMemberRepository transportMemberRepository;
    @Mock ActivityRepository activityRepository;
    @Mock UserRepository userRepository;
    @Mock FcmService fcmService;

    @InjectMocks TaxiSettlementService service;

    private static final Long ACTIVITY_ID = 5L;
    private static final Long GROUP_ID = 3L;
    private static final Long PAYER_ID = 1L;

    private TransportGroup group;
    private Activity activity;

    @BeforeEach
    void setUp() {
        activity = mock(Activity.class);
        given(activity.getId()).willReturn(ACTIVITY_ID);
        group = mock(TransportGroup.class);
        given(group.getActivity()).willReturn(activity);
        given(transportGroupRepository.findById(GROUP_ID)).willReturn(Optional.of(group));
        given(transportGroupRepository.findByIdForUpdate(GROUP_ID)).willReturn(Optional.of(group));
        given(activityRepository.findById(ACTIVITY_ID)).willReturn(Optional.of(activity));

        User payer = mock(User.class);
        given(payer.getId()).willReturn(PAYER_ID);
        given(payer.getName()).willReturn("김결제");
        given(userRepository.findById(PAYER_ID)).willReturn(Optional.of(payer));
        given(transportMemberRepository.existsByTransportGroupAndUserId(group, PAYER_ID)).willReturn(true);
        given(settlementRepository.findByTransportGroup(group)).willReturn(Optional.empty());

        TransportMember m1 = mock(TransportMember.class);
        TransportMember m2 = mock(TransportMember.class);
        User rider = mock(User.class);
        given(rider.getId()).willReturn(2L);
        given(m1.getUser()).willReturn(payer);
        given(m2.getUser()).willReturn(rider);
        given(transportMemberRepository.findByTransportGroup(group)).willReturn(List.of(m1, m2));
        given(settlementRepository.save(any(TaxiSettlement.class))).willAnswer(i -> i.getArgument(0));
    }

    private TaxiSettlementRequest request(Integer amount, String bank, String account) {
        TaxiSettlementRequest r = mock(TaxiSettlementRequest.class);
        given(r.getTotalAmount()).willReturn(amount);
        given(r.getAccountBank()).willReturn(bank);
        given(r.getAccountNumber()).willReturn(account);
        given(r.isSendNotification()).willReturn(false);
        return r;
    }

    private BusinessException create(Long activityId, TaxiSettlementRequest r) {
        Throwable thrown = catchThrowable(() -> service.create(activityId, GROUP_ID, r, PAYER_ID));
        assertThat(thrown).isInstanceOf(BusinessException.class);
        return (BusinessException) thrown;
    }

    // ---------------------------------------------------------------- 통과

    @Test
    @DisplayName("통과: 1원, 서버 상한, 앱의 정상 값(하이픈 있음/없음)은 등록되고 1인당 금액은 서버가 계산한다")
    void valid_values_createSettlement() {
        String[][] cases = {
                {"1", "국민은행", "12345678"},
                {"10000000", "카카오뱅크", "3333-01-1234567"},
                {"12000", "신한은행", "110123456789"},
                {"1000000", "토스뱅크", "1000-1234-5678"},
                {"32000", "새마을금고", "9003-2-123456-78"},
        };
        for (String[] c : cases) {
            reset(settlementRepository);
            given(settlementRepository.findByTransportGroup(group)).willReturn(Optional.empty());
            given(settlementRepository.save(any(TaxiSettlement.class))).willAnswer(i -> i.getArgument(0));

            service.create(ACTIVITY_ID, GROUP_ID, request(Integer.parseInt(c[0]), c[1], c[2]), PAYER_ID);

            ArgumentCaptor<TaxiSettlement> saved = ArgumentCaptor.forClass(TaxiSettlement.class);
            verify(settlementRepository).save(saved.capture());
            assertThat(saved.getValue().getTotalAmount()).isEqualTo(Integer.parseInt(c[0]));
            assertThat(saved.getValue().getAmountPerPerson()).isEqualTo(Integer.parseInt(c[0]) / 2);
            assertThat(saved.getValue().getAccountBank()).isEqualTo(c[1]);
            assertThat(saved.getValue().getAccountNumber()).isEqualTo(c[2]);
        }
    }

    @Test
    @DisplayName("통과: 앞뒤 공백은 지우고 저장한다 (앱도 앞뒤 공백을 지우고 보낸다)")
    void trimsSurroundingWhitespace() {
        service.create(ACTIVITY_ID, GROUP_ID, request(12000, "  국민은행 ", " 123-456-789\n"), PAYER_ID);

        ArgumentCaptor<TaxiSettlement> saved = ArgumentCaptor.forClass(TaxiSettlement.class);
        verify(settlementRepository).save(saved.capture());
        assertThat(saved.getValue().getAccountBank()).isEqualTo("국민은행");
        assertThat(saved.getValue().getAccountNumber()).isEqualTo("123-456-789");
    }

    // ---------------------------------------------------------------- 거절

    @Test
    @DisplayName("거절: 총액 0, 음수, 상한 초과, 없음 → INVALID_INPUT, 저장하지 않는다")
    void invalidAmount_rejected() {
        for (Integer amount : new Integer[] {0, -1, -5000, 10_000_001, null}) {
            BusinessException e = create(ACTIVITY_ID, request(amount, "국민은행", "123-456-789"));
            assertThat(e.getCode()).isEqualTo("INVALID_INPUT");
            assertThat(e.getMessage()).isEqualTo(SettlementPolicy.AMOUNT_MESSAGE);
        }
        verify(settlementRepository, never()).save(any());
        verify(paymentRepository, never()).save(any());
    }

    @Test
    @DisplayName("거절: 공백 은행명, 빈 계좌, 문자 섞인 계좌, 자릿수 부족과 초과 → INVALID_INPUT")
    void invalidBankAndAccount_rejected() {
        assertThat(create(ACTIVITY_ID, request(12000, "   ", "123-456-789")).getMessage())
                .isEqualTo(SettlementPolicy.BANK_MESSAGE);
        assertThat(create(ACTIVITY_ID, request(12000, "국민은행", "")).getMessage())
                .isEqualTo(SettlementPolicy.ACCOUNT_MESSAGE);
        for (String bad : new String[] {"12ab5678", "1234567", "123456789012345678901", "1234 5678 90"}) {
            BusinessException e = create(ACTIVITY_ID, request(12000, "국민은행", bad));
            assertThat(e.getCode()).isEqualTo("INVALID_INPUT");
            assertThat(e.getMessage()).isEqualTo(SettlementPolicy.ACCOUNT_MESSAGE);
        }
        verify(settlementRepository, never()).save(any());
    }

    @Test
    @DisplayName("거절: 호차가 다른 활동의 것이면 없는 호차와 같게 404(RESOURCE_NOT_FOUND)")
    void groupOfOtherActivity_rejected() {
        Activity other = mock(Activity.class);
        given(other.getId()).willReturn(99L);
        given(group.getActivity()).willReturn(other);

        BusinessException e = create(ACTIVITY_ID, request(12000, "국민은행", "123-456-789"));

        assertThat(e.getCode()).isEqualTo("RESOURCE_NOT_FOUND");
        assertThat(e.getMessage()).isEqualTo("존재하지 않는 호차입니다.");
        verify(settlementRepository, never()).save(any());
    }

    // ---------------------------------------------------------------- 기존 동작

    @Test
    @DisplayName("유지: 호차 멤버가 아니면 입력이 틀려도 먼저 403(FORBIDDEN)")
    void notMember_stillForbidden_beforeValidation() {
        given(transportMemberRepository.existsByTransportGroupAndUserId(group, PAYER_ID)).willReturn(false);

        BusinessException e = create(ACTIVITY_ID, request(0, "", ""));

        assertThat(e.getCode()).isEqualTo("FORBIDDEN");
    }

    @Test
    @DisplayName("유지: 이미 정산이 있으면 409(ALREADY_EXISTS)이고, 입력이 틀려도 먼저 알린다")
    void alreadyExists_stillConflict() {
        given(settlementRepository.findByTransportGroup(group)).willReturn(Optional.of(mock(TaxiSettlement.class)));

        BusinessException e = create(ACTIVITY_ID, request(0, "", ""));

        assertThat(e.getCode()).isEqualTo("ALREADY_EXISTS");
        assertThat(e.getMessage()).isEqualTo("이미 정산이 등록되어 있습니다.");
    }

    @Test
    @DisplayName("유지: 없는 활동과 없는 호차는 404 RESOURCE_NOT_FOUND (기존 문구)")
    void missingActivityOrGroup_stillNotFound() {
        given(activityRepository.findById(404L)).willReturn(Optional.empty());
        BusinessException noActivity = create(404L, request(12000, "국민은행", "123-456-789"));
        assertThat(noActivity.getCode()).isEqualTo("RESOURCE_NOT_FOUND");
        assertThat(noActivity.getMessage()).isEqualTo("존재하지 않는 활동입니다.");

        given(transportGroupRepository.findByIdForUpdate(GROUP_ID)).willReturn(Optional.empty());
        BusinessException noGroup = create(ACTIVITY_ID, request(12000, "국민은행", "123-456-789"));
        assertThat(noGroup.getCode()).isEqualTo("RESOURCE_NOT_FOUND");
        assertThat(noGroup.getMessage()).isEqualTo("존재하지 않는 호차입니다.");
    }

    @Test
    @DisplayName("호차는 잠금 읽기로 가장 먼저 읽는다 (재배정과 초기화와 서로 기다린다)")
    void groupIsLockedFirst() {
        service.create(ACTIVITY_ID, GROUP_ID, request(12000, "국민은행", "123-456-789"), PAYER_ID);

        var order = inOrder(transportGroupRepository, activityRepository);
        order.verify(transportGroupRepository).findByIdForUpdate(GROUP_ID);
        order.verify(activityRepository).findById(ACTIVITY_ID);
    }

    // ---------------------------------------------------------------- 조회

    @Test
    @DisplayName("조회: 정산이 없으면 SETTLEMENT_NOT_FOUND이고 문구는 기존 그대로 (HTTP 404는 핸들러 테스트)")
    void getSettlement_none_hasOwnCode() {
        given(transportMemberRepository.existsByTransportGroupAndUserId(group, PAYER_ID)).willReturn(true);

        Throwable thrown = catchThrowable(() -> service.getSettlement(ACTIVITY_ID, GROUP_ID, PAYER_ID));

        BusinessException e = (BusinessException) thrown;
        assertThat(e.getCode()).isEqualTo("SETTLEMENT_NOT_FOUND");
        assertThat(e.getMessage()).isEqualTo("정산 정보가 없습니다.");
    }

    @Test
    @DisplayName("조회: 없는 호차는 여전히 RESOURCE_NOT_FOUND, 멤버가 아니면 FORBIDDEN")
    void getSettlement_otherErrors_unchanged() {
        given(transportGroupRepository.findById(77L)).willReturn(Optional.empty());
        BusinessException gone = (BusinessException) catchThrowable(
                () -> service.getSettlement(ACTIVITY_ID, 77L, PAYER_ID));
        assertThat(gone.getCode()).isEqualTo("RESOURCE_NOT_FOUND");

        given(transportMemberRepository.existsByTransportGroupAndUserId(group, 50L)).willReturn(false);
        BusinessException forbidden = (BusinessException) catchThrowable(
                () -> service.getSettlement(ACTIVITY_ID, GROUP_ID, 50L));
        assertThat(forbidden.getCode()).isEqualTo("FORBIDDEN");
    }
}
