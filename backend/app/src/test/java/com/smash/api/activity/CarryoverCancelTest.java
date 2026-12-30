package com.smash.api.activity;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import com.smash.api.attendent.AttendanceResponse;
import com.smash.api.attendent.AttendanceService;
import com.smash.api.guarantee.GuaranteePeriod;
import com.smash.api.guarantee.GuaranteeTestBase;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.User;
import com.smash.scheduler.ActivityScheduler;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.Mockito;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * 취소된 활동에 한 이월: 날짜를 풀어 주고, 복구하면 그 사이에 쓰지 않은 부원만 되살린다.
 * 2099년 6월: 월요일은 1, 8, 15, 22일. 나는 월요일 조, 이월은 수(3일), 목(4일), 금(5일) 활동에서 한다
 */
class CarryoverCancelTest extends GuaranteeTestBase {

    ActivityService service;
    MyParticipationService myParticipations;
    AttendanceService attendance;
    User me;
    User other;
    Activity wed;
    Activity thu;
    Activity fri;
    Activity pastMon;
    GuaranteePeriod round;

    private static LocalDate j(int day) {
        return LocalDate.of(2099, 6, day);
    }

    @BeforeEach
    void setUp() {
        service = new ActivityService(activityRepository, participationRepository, userRepository,
                Mockito.mock(ActivityScheduler.class), periodService, groupRepository, counter);
        myParticipations = new MyParticipationService(userRepository, activityRepository, participationRepository,
                groupRepository, periodService, counter);
        attendance = new AttendanceService(groupRepository, userRepository, activityRepository,
                participationRepository, periodService, counter);
        activateAllDays();
        round("6월", j(1), j(26));
        today(j(3));
        round = periodService.periodFor(j(3));
        me = user("가", mon13);
        other = user("나", mon13);
        pastMon = regular(mon13, j(1));
        wed = regular(wed13, j(3));
        thu = regular(group(DayOfWeek.THU), j(4));
        fri = regular(group(DayOfWeek.FRI), j(5));
        flushClear();
    }

    private Group group(DayOfWeek day) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(TimeSlot.SLOT_13_15).build());
    }

    private static <R> R json(String text, Class<R> type) {
        try {
            return new ObjectMapper().registerModule(new JavaTimeModule()).readValue(text, type);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private void respond(User u, Activity a, String type, LocalDate date) {
        service.participate(u.getId(), a.getId(), json("{\"type\":\"" + type + "\""
                + (date == null ? "" : ",\"targetDate\":\"" + date + "\"") + "}", ParticipationRequest.class));
        flushClear();
    }

    private void carry(Activity a, LocalDate date) {
        respond(me, a, "CARRYOVER", date);
    }

    private void cancelled(Activity a, boolean value) {
        service.updateActivity(a.getId(), json("{\"isCancelled\":" + value + "}", ActivityUpdateRequest.class));
        flushClear();
    }

    private List<LocalDate> candidates(User u, Activity a) {
        return service.getCarryoverCandidates(u.getId(), a.getId(), true).stream()
                .map(CarryoverCandidateResponse::getDate).toList();
    }

    /** 내 기록 화면의 줄: "활동일 유형 쓴날" */
    private List<String> records(User u) {
        return myParticipations.getMyParticipations(u.getId(), "2099-06-01", "2099-06-30").getItems().stream()
                .map(i -> i.getActivityDate().getDayOfMonth() + " " + i.getType()
                        + (i.getCarryoverTargetDate() == null ? "" : " " + i.getCarryoverTargetDate().getDayOfMonth()))
                .toList();
    }

    /** 부원 일정 탭(기간, 달)과 임원 출석 현황(날짜, 달)의 충족 횟수가 모두 같은지 보고 그 값을 준다 */
    private int fulfilled(User u) {
        var mine = myParticipations.getMyParticipations(u.getId(), "2099-06-01", "2099-06-26");
        int value = mine.getPeriods().get(0).getParticipatedCount();
        assertThat(mine.getMonths().get(0).getParticipatedCount()).isEqualTo(value);
        assertThat(ofAdmin(attendance.getAttendanceByDate(mon13.getId(), "2099-06-03"), u)).isEqualTo(value);
        assertThat(ofAdmin(attendance.getAttendance(mon13.getId(), 2099, 6), u)).isEqualTo(value);
        assertThat(mine.getPeriods().get(0).getGuaranteedCount())
                .isEqualTo(attendance.getAttendanceByDate(mon13.getId(), "2099-06-03").getGuaranteedCount());
        return value;
    }

    private static int ofAdmin(AttendanceResponse r, User u) {
        return r.getMembers().stream().filter(m -> m.getUserId().equals(u.getId())).findFirst().orElseThrow().getFulfilled();
    }

    private void rejected(Runnable action, String code) {
        assertThatThrownBy(action::run).isInstanceOf(BusinessException.class).extracting("code").isEqualTo(code);
        em.clear();
    }

    @ParameterizedTest(name = "쓴 날 6/{0}")
    @ValueSource(ints = {1, 8})
    @DisplayName("활동이 취소되면 이월에 쓴 날짜(지난날, 예정 날짜)가 풀려 다른 이월에 다시 쓸 수 있다")
    void cancel_freesDate(int day) {
        carry(wed, j(day));
        assertThat(candidates(me, thu)).doesNotContain(j(day));

        cancelled(wed, true);
        assertThat(candidates(me, thu)).contains(j(day));
        assertThat(records(me)).isEmpty();
        assertThat(fulfilled(me)).isZero();

        carry(thu, j(day));
        assertThat(records(me)).containsExactly("4 CARRYOVER " + day);
        assertThat(fulfilled(me)).isEqualTo(1);
        rejected(() -> carry(fri, j(day)), "INVALID_CARRYOVER_TARGET");
    }

    @Test
    @DisplayName("옛 앱처럼 활동 id로 다시 써도 저장된다. 날짜 열이 생기기 전의 기록도 같다")
    void cancel_freesActivityId() {
        String body = "{\"type\":\"CARRYOVER\",\"targetActivityId\":" + pastMon.getId() + "}";
        service.participate(me.getId(), wed.getId(), json(body, ParticipationRequest.class));
        em.flush();
        em.createNativeQuery("update participation set carryover_target_date = null").executeUpdate();
        em.clear();
        cancelled(wed, true);

        service.participate(me.getId(), thu.getId(), json(body, ParticipationRequest.class));
        flushClear();
        assertThat(records(me)).containsExactly("4 CARRYOVER 1");

        cancelled(thu, true);
        cancelled(wed, false);
        assertThat(records(me)).containsExactly("3 CARRYOVER 1");
        assertThat(myParticipations.getMyParticipations(me.getId(), "2099-06-01", "2099-06-30").getItems().get(0)
                .getCarryoverTargetActivityId()).isEqualTo(pastMon.getId());
    }

    @Test
    @DisplayName("활동이 취소되면 이월에 쓴 날의 정규 참여를 할 수 있다")
    void cancel_allowsRegular() {
        carry(wed, j(8));
        Activity mon = regular(mon13, j(8));
        rejected(() -> respond(me, mon, "REGULAR", null), "INVALID_REQUEST");

        cancelled(wed, true);
        respond(me, mon, "REGULAR", null);
        assertThat(records(me)).containsExactly("8 REGULAR");
        assertThat(fulfilled(me)).isEqualTo(1);
    }

    @ParameterizedTest(name = "쓴 날 6/{0}")
    @ValueSource(ints = {1, 8})
    @DisplayName("복구: 그 사이에 쓰지 않았으면 이월이 되살아나고 날짜는 다시 쓴 날이 된다")
    void restore_revives(int day) {
        carry(wed, j(day));
        cancelled(wed, true);
        cancelled(wed, false);

        assertThat(records(me)).containsExactly("3 CARRYOVER " + day);
        assertThat(fulfilled(me)).isEqualTo(1);
        assertThat(candidates(me, thu)).doesNotContain(j(day));
    }

    @Test
    @DisplayName("복구: 다른 이월에 쓴 부원은 나중 선택이 남고, 쓰지 않은 부원만 되살아난다")
    void restore_keepsLaterCarryover() {
        carry(wed, j(8));
        respond(other, wed, "CARRYOVER", j(8));
        cancelled(wed, true);
        carry(thu, j(8));
        cancelled(wed, false);

        assertThat(records(me)).containsExactly("4 CARRYOVER 8");
        assertThat(fulfilled(me)).isEqualTo(1);
        assertThat(records(other)).containsExactly("3 CARRYOVER 8");
        assertThat(fulfilled(other)).isEqualTo(1);
    }

    @Test
    @DisplayName("복구: 그날 정규 참여를 한 부원은 정규 참여가 남고 이월은 되살아나지 않는다")
    void restore_keepsLaterRegular() {
        carry(wed, j(8));
        Activity mon = regular(mon13, j(8));
        cancelled(wed, true);
        respond(me, mon, "REGULAR", null);
        cancelled(wed, false);

        assertThat(records(me)).containsExactly("8 REGULAR");
        assertThat(fulfilled(me)).isEqualTo(1);
    }

    @Test
    @DisplayName("복구: 다시 썼다가 그 응답을 스스로 취소했으면 날짜가 비어 있으므로 되살아난다")
    void restore_afterLaterChoiceWithdrawn() {
        carry(wed, j(8));
        cancelled(wed, true);
        carry(thu, j(8));
        service.cancelParticipation(me.getId(), thu.getId());
        flushClear();
        cancelled(wed, false);
        assertThat(records(me)).containsExactly("3 CARRYOVER 8");
    }

    @Test
    @DisplayName("취소와 복구를 여러 번 반복해도 한 날짜는 한 번만 쓰이고, 잃는 기록이 없다")
    void repeated() {
        carry(wed, j(8));
        cancelled(wed, true);
        carry(thu, j(8));
        cancelled(thu, true);
        carry(fri, j(8));
        cancelled(wed, false);
        cancelled(thu, false);
        assertThat(records(me)).containsExactly("5 CARRYOVER 8");
        assertThat(fulfilled(me)).isEqualTo(1);

        for (int i = 0; i < 2; i++) {
            cancelled(wed, true);
            cancelled(thu, true);
            cancelled(fri, true);
            assertThat(fulfilled(me)).isZero();
            cancelled(thu, false); // 셋 다 비어 있을 때 먼저 복구된 활동의 이월이 되살아난다
            cancelled(fri, false);
            cancelled(wed, false);
            assertThat(records(me)).containsExactly("4 CARRYOVER 8");
            assertThat(fulfilled(me)).isEqualTo(1);
        }
    }

    @Test
    @DisplayName("정규 참여한 활동과 이월한 활동이 엇갈려 취소되고 복구돼도 같은 날을 두 번 세지 않는다")
    void restoreRegularDay() {
        carry(wed, j(8));
        Activity mon = regular(mon13, j(8));
        cancelled(wed, true);
        respond(me, mon, "REGULAR", null);
        cancelled(mon, true);
        cancelled(wed, false); // 정규 참여한 활동이 취소 상태라 이월이 되살아난다
        assertThat(records(me)).containsExactly("3 CARRYOVER 8");

        cancelled(mon, false); // 나중에 한 선택인 정규 참여가 남는다
        assertThat(records(me)).containsExactly("8 REGULAR");
        assertThat(fulfilled(me)).isEqualTo(1);
    }

    @Test
    @DisplayName("되살아나지 않은 이월은 응답이 없는 것과 같다: 참여자, 상세, 요약에 없고 다시 응답할 수 있다")
    void notRevived_isLikeNoResponse() {
        carry(wed, j(8));
        cancelled(wed, true);
        carry(thu, j(8));
        cancelled(wed, false);

        assertThat(service.getParticipants(wed.getId())).isEmpty();
        assertThat(service.getActivityDetail(me.getId(), wed.getId()).getSummary().getCarryover()).isZero();
        assertThat(service.getActivitiesByDate("2099-06-03").get(0).getSummary().getCarryover()).isZero();
        assertThat(participationRepository.existsByActivityAndUser(wed, me)).isFalse();
        java.util.List<String> before = records(me);
        service.cancelParticipation(me.getId(), wed.getId()); // 취소할 응답이 없으면 그대로 성공이고 아무것도 바뀌지 않는다
        flushClear();
        assertThat(records(me)).isEqualTo(before);
        rejected(() -> service.updateTravelType(me.getId(), wed.getId(),
                json("{\"travelType\":\"ALONE\"}", TravelTypeRequest.class)), "NOT_PARTICIPATED");

        carry(wed, j(15));
        assertThat(records(me)).containsExactly("3 CARRYOVER 15", "4 CARRYOVER 8");
        assertThat(fulfilled(me)).isEqualTo(2);
        respond(me, wed, "OTHER_GROUP", null);
        assertThat(records(me)).containsExactly("3 OTHER_GROUP", "4 CARRYOVER 8");
    }

    @Test
    @DisplayName("같은 값으로 다시 저장하거나 유형만 바꾸면 이월은 달라지지 않는다")
    void sameValue() {
        carry(wed, j(8));
        cancelled(wed, true);
        cancelled(wed, true);
        carry(thu, j(8));
        cancelled(wed, false);
        service.cancelParticipation(me.getId(), thu.getId());
        flushClear();

        cancelled(wed, false); // 취소 상태가 아니었으므로 복구가 아니다
        service.updateActivity(wed.getId(), json("{\"activityType\":\"FREE\"}", ActivityUpdateRequest.class));
        flushClear();
        assertThat(records(me)).isEmpty();
        assertThat(activityRepository.findById(wed.getId()).orElseThrow().getActivityType()).isEqualTo(ActivityType.FREE);
    }

    @Test
    @DisplayName("취소된 활동의 정규 참여는 충족에 들어가지 않고, 복구하면 다시 들어간다")
    void cancelledRegular_notFulfilled() {
        Activity mon = regular(mon13, j(8));
        respond(me, mon, "REGULAR", null);
        assertThat(fulfilled(me)).isEqualTo(1);
        cancelled(mon, true);
        assertThat(fulfilled(me)).isZero();
        cancelled(mon, false);
        assertThat(fulfilled(me)).isEqualTo(1);
    }

    @Test
    @DisplayName("오늘 그 날짜를 쓴 이월의 활동이 취소되면 마감 알림 대상에 다시 들어간다")
    void cancel_reminderTarget() {
        carry(wed, j(8));
        assertThat(participationRepository.findUserIdsWhoUsedCarryoverDate(j(8))).containsExactly(me.getId());
        cancelled(wed, true);
        assertThat(participationRepository.findUserIdsWhoUsedCarryoverDate(j(8))).isEmpty();
    }
}
