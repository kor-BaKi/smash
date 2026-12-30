package com.smash.api.transport;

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
import org.mockito.InOrder;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.transaction.annotation.Transactional;

import java.lang.reflect.Method;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.*;

/** 정산이 등록된 호차가 있으면 재배정(POST)과 초기화(DELETE)는 아무것도 지우기 전에 거절한다 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class TransportSettlementGuardTest {

    @Mock TransportGroupRepository transportGroupRepository;
    @Mock TransportMemberRepository transportMemberRepository;
    @Mock ActivityRepository activityRepository;
    @Mock UserRepository userRepository;
    @Mock TaxiSettlementRepository taxiSettlementRepository;
    @Mock TransportPushService pushService;
    @Mock com.smash.domain.group.GroupRepository groupRepository;

    @InjectMocks TransportService transportService;

    private Activity activity;
    private TransportGroup group1;
    private TransportGroup group2;
    private TransportGroup group3;

    @BeforeEach
    void setUp() {
        activity = mock(Activity.class);
        group1 = mock(TransportGroup.class);
        group2 = mock(TransportGroup.class);
        group3 = mock(TransportGroup.class);
        given(activity.getGroup()).willReturn(mock(com.smash.domain.group.Group.class));
        given(activityRepository.findByIdForShare(1L)).willReturn(Optional.of(activity));
        org.mockito.Mockito.lenient().when(activityRepository.findById(1L)).thenReturn(Optional.of(activity));
        given(transportGroupRepository.findByActivityIdForUpdate(1L))
                .willReturn(List.of(group1, group2, group3));
    }

    private TransportGroupRequest request() {
        TransportGroupRequest request = new TransportGroupRequest();
        TransportGroupRequest.Group g = new TransportGroupRequest.Group();
        set(g, "memberIds", List.of(7L));
        set(request, "groups", List.of(g));
        return request;
    }

    private static void set(Object target, String field, Object value) {
        try {
            var f = target.getClass().getDeclaredField(field);
            f.setAccessible(true);
            f.set(target, value);
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    private void settlementOnGroup(TransportGroup g) {
        given(taxiSettlementRepository.findByTransportGroupIn(any()))
                .willReturn(List.of(mock(TaxiSettlement.class)));
    }

    private void assertRejected(Throwable thrown) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        BusinessException e = (BusinessException) thrown;
        assertThat(e.getCode()).isEqualTo("SETTLEMENT_EXISTS");
        assertThat(e.getMessage())
                .isEqualTo("정산이 등록된 호차가 있어서 바꿀 수 없어요. 결제자가 정산을 삭제한 뒤에 바꿀 수 있어요.");
    }

    private void verifyNothingChanged() {
        verify(transportMemberRepository, never()).deleteByTransportGroup(any());
        verify(transportGroupRepository, never()).deleteByActivity(any());
        verify(transportGroupRepository, never()).save(any());
        verify(transportMemberRepository, never()).save(any());
    }

    @Test
    @DisplayName("재배정: 호차 중 하나라도 정산이 있으면 SETTLEMENT_EXISTS로 거절하고 아무것도 지우거나 만들지 않는다")
    void assign_rejected_whenAnySettlement() {
        settlementOnGroup(group3);

        Throwable thrown = catchThrowable(() -> transportService.assign(1L, request()));

        assertRejected(thrown);
        verifyNothingChanged();
    }

    @Test
    @DisplayName("초기화: 호차 중 하나라도 정산이 있으면 SETTLEMENT_EXISTS로 거절하고 아무것도 지우지 않는다")
    void reset_rejected_whenAnySettlement() {
        settlementOnGroup(group1);

        Throwable thrown = catchThrowable(() -> transportService.reset(1L));

        assertRejected(thrown);
        verifyNothingChanged();
    }

    @Test
    @DisplayName("재배정: 정산이 없으면 기존 순서대로 멤버, 호차를 지우고 새로 만든다 (검사가 삭제보다 먼저)")
    void assign_noSettlement_checksBeforeDeleting() {
        given(taxiSettlementRepository.findByTransportGroupIn(any())).willReturn(List.of());
        TransportGroup saved = mock(TransportGroup.class);
        given(transportGroupRepository.save(any())).willReturn(saved);
        given(userRepository.findById(7L)).willReturn(Optional.of(mock(User.class)));

        transportService.assign(1L, request());

        InOrder order = inOrder(transportGroupRepository, taxiSettlementRepository, transportMemberRepository);
        order.verify(transportGroupRepository).findByActivityIdForUpdate(1L);
        order.verify(taxiSettlementRepository).findByTransportGroupIn(any());
        order.verify(transportMemberRepository).deleteByTransportGroup(group1);
        order.verify(transportMemberRepository).deleteByTransportGroup(group2);
        order.verify(transportMemberRepository).deleteByTransportGroup(group3);
        order.verify(transportGroupRepository).deleteByActivity(activity);
        order.verify(transportGroupRepository).save(any());
    }

    @Test
    @DisplayName("검사는 활동의 모든 호차를 한 번에 넘긴다 (마지막 호차의 정산도 놓치지 않는다)")
    void checksEveryGroup() {
        List<TransportGroup> all = List.of(group1, group2, group3);
        given(taxiSettlementRepository.findByTransportGroupIn(any())).willReturn(List.of());
        given(taxiSettlementRepository.findByTransportGroupIn(all))
                .willReturn(List.of(mock(TaxiSettlement.class)));

        assertRejected(catchThrowable(() -> transportService.assign(1L, request())));
        assertRejected(catchThrowable(() -> transportService.reset(1L)));
        verifyNothingChanged();
    }

    @Test
    @DisplayName("초기화: 정산이 없으면 지운다 (검사가 삭제보다 먼저)")
    void reset_noSettlement_checksBeforeDeleting() {
        given(taxiSettlementRepository.findByTransportGroupIn(any())).willReturn(List.of());

        transportService.reset(1L);

        InOrder order = inOrder(transportGroupRepository, taxiSettlementRepository, transportMemberRepository);
        order.verify(transportGroupRepository).findByActivityIdForUpdate(1L);
        order.verify(taxiSettlementRepository).findByTransportGroupIn(any());
        order.verify(transportMemberRepository).deleteByTransportGroup(group1);
        order.verify(transportGroupRepository).deleteByActivity(activity);
    }

    @Test
    @DisplayName("호차가 아직 없는 활동은 정산을 조회하지 않고 그대로 배정과 초기화가 된다")
    void noGroups_noSettlementQuery() {
        given(transportGroupRepository.findByActivityIdForUpdate(1L)).willReturn(List.of());
        given(transportGroupRepository.save(any())).willReturn(mock(TransportGroup.class));
        given(userRepository.findById(7L)).willReturn(Optional.of(mock(User.class)));

        transportService.assign(1L, request());
        transportService.reset(1L);

        verify(taxiSettlementRepository, never()).findByTransportGroupIn(any());
    }

    @Test
    @DisplayName("존재하지 않는 활동은 기존처럼 404(RESOURCE_NOT_FOUND)")
    void unknownActivity_notFound() {
        given(transportGroupRepository.findByActivityIdForUpdate(9L)).willReturn(List.of());
        given(activityRepository.findByIdForShare(9L)).willReturn(Optional.empty());

        for (Runnable call : List.<Runnable>of(
                () -> transportService.assign(9L, request()), () -> transportService.reset(9L))) {
            Throwable thrown = catchThrowable(call::run);
            assertThat(thrown).isInstanceOf(BusinessException.class);
            assertThat(((BusinessException) thrown).getCode()).isEqualTo("RESOURCE_NOT_FOUND");
        }
    }

    @Test
    @DisplayName("재배정과 초기화는 둘 다 @Transactional이다 (중간 실패 때 전부 취소)")
    void bothAreTransactional() throws Exception {
        Method assign = TransportService.class.getMethod("assign", Long.class, TransportGroupRequest.class);
        Method reset = TransportService.class.getMethod("reset", Long.class);
        assertThat(assign.isAnnotationPresent(Transactional.class)).isTrue();
        assertThat(reset.isAnnotationPresent(Transactional.class)).isTrue();
    }
}
