package com.smash.api.activity;

import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.group.Group;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import com.smash.scheduler.ActivityScheduler;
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
import org.springframework.dao.DataIntegrityViolationException;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;

@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class ActivityServiceTest {

    @Mock ActivityRepository activityRepository;
    @Mock ParticipationRepository participationRepository;
    @Mock UserRepository userRepository;
    @Mock ActivityScheduler activityScheduler;
    @Mock com.smash.api.guarantee.GuaranteePeriodService periodService;

    @InjectMocks ActivityService activityService;

    private static final Long USER_ID = 1L;
    private static final Long GROUP_ID = 5L;
    private static final Long OTHER_GROUP_ID = 9L;
    private static final Long CURRENT_ID = 100L;
    private static final Long FUTURE_ID = 101L;

    private User user;
    private Activity current;   // 오늘 응답하려는 활동 (10/14)
    private Activity future;    // 이월 대상 후보 (10/21)

    @BeforeEach
    void setUp() {
        // 회차가 없는 환경: 보장 기간은 달력 월 전체 (예전 "같은 달" 규칙과 같다)
        given(periodService.periodFor(any())).willAnswer(inv -> {
            LocalDate date = inv.getArgument(0);
            java.time.YearMonth ym = java.time.YearMonth.from(date);
            return new com.smash.api.guarantee.GuaranteePeriod(ym.atDay(1), ym.atEndOfMonth(),
                    com.smash.api.guarantee.PeriodKind.CALENDAR, null, ym.getMonthValue() + "월");
        });
        user = mock(User.class);
        given(user.getGroupId()).willReturn(GROUP_ID);
        given(userRepository.findById(USER_ID)).willReturn(Optional.of(user));
        given(userRepository.findByIdForUpdate(USER_ID)).willReturn(Optional.of(user));

        current = activity(CURRENT_ID, LocalDate.of(2026, 10, 14), OTHER_GROUP_ID);
        future = activity(FUTURE_ID, LocalDate.of(2026, 10, 21));
        given(activityRepository.findById(CURRENT_ID)).willReturn(Optional.of(current));
        given(activityRepository.findById(FUTURE_ID)).willReturn(Optional.of(future));
        given(activityRepository.findActivitiesByGroupAndMonth(eq(GROUP_ID), any(), any()))
                .willReturn(List.of(current, future));

        given(participationRepository.findByActivityAndUser(current, user))
                .willReturn(Optional.empty());
    }

    // 주의: given(...) 인자 위치에서 호출하지 말고 변수에 먼저 담아 사용할 것
    private Activity activity(Long id, LocalDate date) {
        return activity(id, date, GROUP_ID);
    }

    private Activity activity(Long id, LocalDate date, Long groupId) {
        Group group = mock(Group.class);
        given(group.getId()).willReturn(groupId);

        Activity a = mock(Activity.class);
        given(a.getId()).willReturn(id);
        given(a.getActivityDate()).willReturn(date);
        given(a.getGroup()).willReturn(group);
        given(a.getActivityType()).willReturn(ActivityType.REGULAR);
        given(a.isVoteClosed()).willReturn(false);
        return a;
    }

    private ParticipationRequest request(ParticipationType type, Long targetId) {
        ParticipationRequest r = mock(ParticipationRequest.class);
        given(r.getType()).willReturn(type);
        given(r.getTargetActivityId()).willReturn(targetId);
        return r;
    }

    private void assertBusiness(Throwable thrown, String code) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo(code);
    }

    @Test
    @DisplayName("이월: 선택 가능한 미래 날짜면 이월 참여가 저장된다")
    void carryover_validTarget_saved() {
        ParticipationRequest req = request(ParticipationType.CARRYOVER, FUTURE_ID);

        activityService.participate(USER_ID, CURRENT_ID, req);

        ArgumentCaptor<Participation> captor = ArgumentCaptor.forClass(Participation.class);
        verify(participationRepository).saveAndFlush(captor.capture());
        assertThat(captor.getValue().getType()).isEqualTo(ParticipationType.CARRYOVER);
        assertThat(captor.getValue().getCarryoverTarget()).isSameAs(future);
    }

    @Test
    @DisplayName("이월: 이미 이월 대상으로 사용한 날짜는 INVALID_CARRYOVER_TARGET (중복 방지)")
    void carryover_alreadyUsedTarget_rejected() {
        given(participationRepository.findUsedCarryoverDates(eq(USER_ID), any(), any()))
                .willReturn(List.of(LocalDate.of(2026, 10, 21)));
        ParticipationRequest req = request(ParticipationType.CARRYOVER, FUTURE_ID);

        Throwable thrown = catchThrowable(
                () -> activityService.participate(USER_ID, CURRENT_ID, req));

        assertBusiness(thrown, "INVALID_CARRYOVER_TARGET");
        verify(participationRepository, never()).saveAndFlush(any());
    }

    @Test
    @DisplayName("이월: 이미 정규 참여한 과거 날짜는 대상이 될 수 없다")
    void carryover_pastAttendedTarget_rejected() {
        Activity past = activity(102L, LocalDate.of(2026, 10, 7));
        given(activityRepository.findById(102L)).willReturn(Optional.of(past));
        given(activityRepository.findActivitiesByGroupAndMonth(eq(GROUP_ID), any(), any()))
                .willReturn(List.of(current, past));
        given(participationRepository.existsByUserAndActivityAndType(
                user, past, ParticipationType.REGULAR)).willReturn(true);
        ParticipationRequest req = request(ParticipationType.CARRYOVER, 102L);

        Throwable thrown = catchThrowable(
                () -> activityService.participate(USER_ID, CURRENT_ID, req));

        assertBusiness(thrown, "INVALID_CARRYOVER_TARGET");
        verify(participationRepository, never()).saveAndFlush(any());
    }

    @Test
    @DisplayName("이월: 대상 활동을 보내지 않으면 INVALID_INPUT")
    void carryover_noTarget_rejected() {
        ParticipationRequest req = request(ParticipationType.CARRYOVER, null);

        Throwable thrown = catchThrowable(
                () -> activityService.participate(USER_ID, CURRENT_ID, req));

        assertBusiness(thrown, "INVALID_INPUT");
    }

    @Test
    @DisplayName("투표가 마감된 활동은 VOTE_CLOSED")
    void participate_voteClosed_rejected() {
        given(current.isVoteClosed()).willReturn(true);
        ParticipationRequest req = request(ParticipationType.REGULAR, null);

        Throwable thrown = catchThrowable(
                () -> activityService.participate(USER_ID, CURRENT_ID, req));

        assertBusiness(thrown, "VOTE_CLOSED");
        verify(participationRepository, never()).saveAndFlush(any());
    }

    @Test
    @DisplayName("이월: 검증을 통과해도 DB 유니크 제약에 걸리면 INVALID_CARRYOVER_TARGET (동시 요청 방어)")
    void carryover_dbConstraintViolation_converted() {
        given(participationRepository.saveAndFlush(any()))
                .willThrow(new DataIntegrityViolationException("duplicate"));
        ParticipationRequest req = request(ParticipationType.CARRYOVER, FUTURE_ID);

        Throwable thrown = catchThrowable(
                () -> activityService.participate(USER_ID, CURRENT_ID, req));

        assertBusiness(thrown, "INVALID_CARRYOVER_TARGET");
    }

    @Test
    @DisplayName("다른 조의 활동에 정규 참여(REGULAR)로 응답하면 INVALID_REQUEST (출석 조작 방지)")
    void participate_regularOnOtherGroupActivity_rejected() {
        // current는 다른 조 활동이므로 서버가 내려주는 버튼은 CARRYOVER / OTHER_GROUP 뿐
        ParticipationRequest req = request(ParticipationType.REGULAR, null);

        Throwable thrown = catchThrowable(
                () -> activityService.participate(USER_ID, CURRENT_ID, req));

        assertBusiness(thrown, "INVALID_REQUEST");
        verify(participationRepository, never()).saveAndFlush(any());
    }

    @Test
    @DisplayName("취소된 활동에는 응답할 수 없다 (INVALID_REQUEST)")
    void participate_cancelledActivity_rejected() {
        given(current.isCancelled()).willReturn(true);
        ParticipationRequest req = request(ParticipationType.OTHER_GROUP, null);

        Throwable thrown = catchThrowable(
                () -> activityService.participate(USER_ID, CURRENT_ID, req));

        assertBusiness(thrown, "INVALID_REQUEST");
        verify(participationRepository, never()).saveAndFlush(any());
    }

    @Test
    @DisplayName("다른 조의 활동에 타조 참여(OTHER_GROUP)로 응답하면 저장된다")
    void participate_otherGroupOnOtherGroupActivity_saved() {
        ParticipationRequest req = request(ParticipationType.OTHER_GROUP, null);

        activityService.participate(USER_ID, CURRENT_ID, req);

        ArgumentCaptor<Participation> captor = ArgumentCaptor.forClass(Participation.class);
        verify(participationRepository).saveAndFlush(captor.capture());
        assertThat(captor.getValue().getType()).isEqualTo(ParticipationType.OTHER_GROUP);
    }

    // ---- E4: 이월 후보에서 자유활동 날 제외 ----

    private Activity freeActivity(Long id, LocalDate date) {
        Activity a = activity(id, date);
        given(a.getActivityType()).willReturn(ActivityType.FREE);
        given(activityRepository.findById(id)).willReturn(Optional.of(a));
        return a;
    }

    @Test
    @DisplayName("E4 이월 후보: 자유활동 날(미래, 과거)은 후보에 나오지 않고 정규활동 날만 나온다")
    void candidates_excludeFreeActivityDays() {
        Activity freeFuture = freeActivity(103L, LocalDate.of(2026, 10, 28));
        Activity freePast = freeActivity(104L, LocalDate.of(2026, 10, 7));
        Activity regularPast = activity(105L, LocalDate.of(2026, 10, 8));
        given(activityRepository.findActivitiesByGroupAndMonth(eq(GROUP_ID), any(), any()))
                .willReturn(List.of(current, future, freeFuture, freePast, regularPast));

        List<CarryoverCandidateResponse> result =
                activityService.getCarryoverCandidates(USER_ID, CURRENT_ID);

        assertThat(result).extracting(CarryoverCandidateResponse::getTargetActivityId)
                .containsExactlyInAnyOrder(FUTURE_ID, 105L);
        assertThat(result).extracting(CarryoverCandidateResponse::getTargetActivityId)
                .doesNotContain(103L, 104L);
    }

    @Test
    @DisplayName("E4 이월 후보: 정규활동 날의 FUTURE, PAST_ABSENT는 그대로 나온다 (회귀)")
    void candidates_regularDaysStillListed() {
        Activity regularPast = activity(105L, LocalDate.of(2026, 10, 8));
        given(activityRepository.findActivitiesByGroupAndMonth(eq(GROUP_ID), any(), any()))
                .willReturn(List.of(current, future, regularPast));

        List<CarryoverCandidateResponse> result =
                activityService.getCarryoverCandidates(USER_ID, CURRENT_ID);

        assertThat(result).hasSize(2);
        assertThat(result).filteredOn(c -> c.getTargetActivityId().equals(FUTURE_ID))
                .extracting(CarryoverCandidateResponse::getStatus).containsExactly("FUTURE");
        assertThat(result).filteredOn(c -> c.getTargetActivityId().equals(105L))
                .extracting(CarryoverCandidateResponse::getStatus).containsExactly("PAST_ABSENT");
    }

    @Test
    @DisplayName("E4 이월 후보: 자유활동 날 외에 이미 정규 참여한 날과 이미 쓴 날은 계속 빠진다 (기존 규칙 유지)")
    void candidates_existingExclusionsUnchanged() {
        Activity attendedPast = activity(106L, LocalDate.of(2026, 10, 7));
        Activity usedFuture = activity(107L, LocalDate.of(2026, 10, 28));
        given(participationRepository.existsByUserAndActivityAndType(
                user, attendedPast, ParticipationType.REGULAR)).willReturn(true);
        given(participationRepository.findUsedCarryoverDates(eq(USER_ID), any(), any()))
                .willReturn(List.of(LocalDate.of(2026, 10, 28)));
        given(activityRepository.findActivitiesByGroupAndMonth(eq(GROUP_ID), any(), any()))
                .willReturn(List.of(current, future, attendedPast, usedFuture));

        List<CarryoverCandidateResponse> result =
                activityService.getCarryoverCandidates(USER_ID, CURRENT_ID);

        assertThat(result).extracting(CarryoverCandidateResponse::getTargetActivityId)
                .containsExactly(FUTURE_ID);
    }

    @Test
    @DisplayName("E4 이월 응답: 자유활동 날을 대상으로 고르면 INVALID_CARRYOVER_TARGET으로 거절된다")
    void carryover_freeActivityTarget_rejected() {
        Activity freeFuture = freeActivity(103L, LocalDate.of(2026, 10, 28));
        given(activityRepository.findActivitiesByGroupAndMonth(eq(GROUP_ID), any(), any()))
                .willReturn(List.of(current, future, freeFuture));
        ParticipationRequest req = request(ParticipationType.CARRYOVER, 103L);

        Throwable thrown = catchThrowable(
                () -> activityService.participate(USER_ID, CURRENT_ID, req));

        assertBusiness(thrown, "INVALID_CARRYOVER_TARGET");
        verify(participationRepository, never()).saveAndFlush(any());
    }

    @Test
    @DisplayName("E4 이월 응답: 자유활동이 섞여 있어도 정규활동 날을 대상으로 고르면 저장된다 (회귀)")
    void carryover_regularTargetAmongFreeDays_saved() {
        Activity freeFuture = freeActivity(103L, LocalDate.of(2026, 10, 28));
        given(activityRepository.findActivitiesByGroupAndMonth(eq(GROUP_ID), any(), any()))
                .willReturn(List.of(current, future, freeFuture));
        ParticipationRequest req = request(ParticipationType.CARRYOVER, FUTURE_ID);

        activityService.participate(USER_ID, CURRENT_ID, req);

        ArgumentCaptor<Participation> captor = ArgumentCaptor.forClass(Participation.class);
        verify(participationRepository).saveAndFlush(captor.capture());
        assertThat(captor.getValue().getCarryoverTarget()).isSameAs(future);
    }

    @Test
    @DisplayName("E4 이월 후보: 활동 유형은 조회 시점의 값을 따른다 (정규였다가 자유로 전환된 날은 빠진다)")
    void candidates_followCurrentActivityType() {
        given(future.getActivityType()).willReturn(ActivityType.REGULAR);
        assertThat(activityService.getCarryoverCandidates(USER_ID, CURRENT_ID))
                .extracting(CarryoverCandidateResponse::getTargetActivityId).containsExactly(FUTURE_ID);

        given(future.getActivityType()).willReturn(ActivityType.FREE);
        assertThat(activityService.getCarryoverCandidates(USER_ID, CURRENT_ID)).isEmpty();
    }

    // ---- 이월 범위: 같은 보장 기간 (확정 재검증도 같은 규칙) ----

    @Test
    @DisplayName("이월 후보 조회는 응답하려는 활동 날짜의 보장 기간(시작~종료)으로 내 조 활동을 읽는다")
    void candidates_usePeriodRange() {
        LocalDate periodStart = LocalDate.of(2026, 9, 30);
        LocalDate periodEnd = LocalDate.of(2026, 10, 21);
        given(periodService.periodFor(current.getActivityDate())).willReturn(new com.smash.api.guarantee.GuaranteePeriod(
                periodStart, periodEnd, com.smash.api.guarantee.PeriodKind.ROUND, 7L, "회차"));

        activityService.getCarryoverCandidates(USER_ID, CURRENT_ID);

        verify(activityRepository).findActivitiesByGroupAndMonth(GROUP_ID, periodStart, periodEnd);
        verify(activityRepository, never()).findActivitiesByGroupAndMonth(eq(GROUP_ID),
                eq(LocalDate.of(2026, 10, 1)), eq(LocalDate.of(2026, 10, 31)));
    }

    @Test
    @DisplayName("이월 확정도 같은 범위로 다시 검증한다: 기간 밖 날짜를 대상으로 보내면 INVALID_CARRYOVER_TARGET")
    void carryover_targetOutsidePeriod_rejected() {
        LocalDate periodStart = LocalDate.of(2026, 10, 12);
        LocalDate periodEnd = LocalDate.of(2026, 10, 18); // 10/21(future)은 기간 밖
        given(periodService.periodFor(current.getActivityDate())).willReturn(new com.smash.api.guarantee.GuaranteePeriod(
                periodStart, periodEnd, com.smash.api.guarantee.PeriodKind.ROUND, 7L, "회차"));
        given(activityRepository.findActivitiesByGroupAndMonth(GROUP_ID, periodStart, periodEnd))
                .willReturn(List.of(current));
        ParticipationRequest req = request(ParticipationType.CARRYOVER, FUTURE_ID);

        Throwable thrown = catchThrowable(() -> activityService.participate(USER_ID, CURRENT_ID, req));

        assertBusiness(thrown, "INVALID_CARRYOVER_TARGET");
        verify(participationRepository, never()).saveAndFlush(any());
    }
}
