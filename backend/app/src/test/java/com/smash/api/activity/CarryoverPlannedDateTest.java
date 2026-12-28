package com.smash.api.activity;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import com.smash.api.guarantee.GuaranteePeriod;
import com.smash.api.guarantee.GuaranteeTestBase;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.user.User;
import com.smash.scheduler.ActivityScheduler;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.mockito.Mockito;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * 아직 활동 행이 없는 예정 날짜를 이월에 쓰기.
 * 투표 마감은 진짜 시계를 보므로 먼 미래(2099년 6월)의 날짜를 쓴다. 회차 6/1(월)~6/26(금), 월요일은 1, 8, 15, 22, 29일
 */
class CarryoverPlannedDateTest extends GuaranteeTestBase {

    ActivityService service;
    MyParticipationService myParticipations;
    User me;
    Activity wed; // 6/3(수) 다른 조 활동. 여기서 이월한다

    private static LocalDate j(int day) {
        return LocalDate.of(2099, 6, day);
    }

    @BeforeEach
    void setUp() {
        service = new ActivityService(activityRepository, participationRepository, userRepository,
                Mockito.mock(ActivityScheduler.class), periodService, groupRepository, counter);
        myParticipations = new MyParticipationService(userRepository, activityRepository, participationRepository,
                groupRepository, periodService, counter);
        assertThat(j(1).getDayOfWeek()).isEqualTo(java.time.DayOfWeek.MONDAY);
        activateAllDays();
        round("6월", j(1), j(26));
        me = user("가", mon13);
        today(j(3));
        wed = regular(wed13, j(3));
    }

    private List<LocalDate> planned(Activity a) {
        return service.getCarryoverCandidates(me.getId(), a.getId(), true).stream()
                .map(CarryoverCandidateResponse::getDate).toList();
    }

    private ParticipationRequest req(String type, Long id, LocalDate date) {
        try {
            return new ObjectMapper().registerModule(new JavaTimeModule()).readValue(
                    "{\"type\":\"" + type + "\"" + (id == null ? "" : ",\"targetActivityId\":" + id)
                            + (date == null ? "" : ",\"targetDate\":\"" + date + "\"") + "}", ParticipationRequest.class);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private void carry(Activity a, Long id, LocalDate date) {
        service.participate(me.getId(), a.getId(), req("CARRYOVER", id, date));
        flushClear();
    }

    private void rejected(Activity a, String type, Long id, LocalDate date, String code) {
        assertThatThrownBy(() -> service.participate(me.getId(), a.getId(), req(type, id, date)))
                .isInstanceOf(BusinessException.class).extracting("code").isEqualTo(code);
    }

    private Participation mine(Activity a) {
        return participationRepository.findByActivityAndUser(a, me).orElseThrow();
    }

    @Test
    @DisplayName("예정 날짜: 활동 날짜 뒤, 같은 보장 기간, 내 조의 요일만 나온다. 상태는 FUTURE이고 활동 id는 null이다")
    void plannedDates() {
        var result = service.getCarryoverCandidates(me.getId(), wed.getId(), true);
        assertThat(result).extracting(CarryoverCandidateResponse::getDate).containsExactly(j(8), j(15), j(22));
        assertThat(result).allSatisfy(c -> {
            assertThat(c.getStatus()).isEqualTo("FUTURE");
            assertThat(c.getTargetActivityId()).isNull();
        });
    }

    @Test
    @DisplayName("파라미터가 없으면 예정 날짜는 나오지 않고 활동이 있는 날만 나온다 (옛 앱)")
    void withoutParameter_noPlanned() {
        Activity past = regular(mon13, j(1));
        assertThat(service.getCarryoverCandidates(me.getId(), wed.getId()))
                .extracting(CarryoverCandidateResponse::getTargetActivityId).containsExactly(past.getId());
        assertThat(planned(wed)).containsExactly(j(1), j(8), j(15), j(22));
    }

    @Test
    @DisplayName("자유활동 기간, 학기 밖, 꺼진 시간대, 이미 행이 있는 취소와 자유활동 날은 예정 후보가 아니다")
    void excludedDates() {
        freePeriod(j(8), j(12));
        assertThat(planned(wed)).containsExactly(j(15), j(22));
        semester(j(1), j(19));
        assertThat(planned(wed)).containsExactly(j(15));
        act(mon13, j(15), ActivityType.REGULAR, true);
        assertThat(planned(wed)).isEmpty();
    }

    @Test
    @DisplayName("내 조의 시간대가 꺼져 있으면 예정 후보가 없다 (같은 요일 다른 시간대가 켜져 있어도)")
    void slotOff() {
        scheduleRepository.findByDayOfWeekAndTimeSlot(DayOfWeek.MON, TimeSlot.SLOT_13_15).orElseThrow().updateActive(false);
        assertThat(planned(wed)).isEmpty();
    }

    @Test
    @DisplayName("이미 지난 활동에서 후보를 봐도 오늘과 지난날은 예정으로 나오지 않는다. 조가 없으면 비어 있다")
    void onlyAfterToday() {
        today(j(8));
        assertThat(planned(wed)).containsExactly(j(15), j(22));
        me.assignGroup(null);
        flushClear();
        assertThat(planned(wed)).isEmpty();
    }

    @Test
    @DisplayName("예정 후보는 보장 횟수가 예측으로 세는 날과 같다")
    void sameAsGuarantee() {
        freePeriod(j(15), j(15));
        GuaranteePeriod period = periodService.periodFor(j(3));
        assertThat(guaranteedOf(mon13, period)).isEqualTo(2);
        assertThat(counter.projectedDates(mon13, period)).containsExactly(j(8), j(22));
    }

    @Test
    @DisplayName("날짜로 확정: 활동 없이 날짜만 저장되고, 조회 응답에 날짜가 나온다. 분모는 그대로고 충족은 1 늘어난다")
    void confirmByDate() {
        GuaranteePeriod period = periodService.periodFor(j(3));
        int before = guaranteedOf(mon13, period);
        carry(wed, null, j(8));

        assertThat(mine(wed).getCarryoverTarget()).isNull();
        assertThat(mine(wed).getCarryoverTargetDate()).isEqualTo(j(8));
        var response = myParticipations.getMyParticipations(me.getId(), j(1).toString(), j(26).toString());
        assertThat(response.getItems()).singleElement().satisfies(i -> {
            assertThat(i.getCarryoverTargetActivityId()).isNull();
            assertThat(i.getCarryoverTargetDate()).isEqualTo(j(8));
        });
        assertThat(guaranteedOf(mon13, period)).isEqualTo(before);
        assertThat(response.getPeriods()).singleElement()
                .satisfies(p -> assertThat(p.getParticipatedCount()).isEqualTo(1));
    }

    @Test
    @DisplayName("날짜로 고른 날에 활동이 이미 있으면 활동 id도 저장한다. id와 날짜를 함께 보내면 같은 날이어야 한다")
    void dateWithRow_andMismatch() {
        Activity past = regular(mon13, j(1));
        rejected(wed, "CARRYOVER", past.getId(), j(8), "INVALID_CARRYOVER_TARGET");
        carry(wed, null, j(1));
        assertThat(mine(wed).getCarryoverTarget().getId()).isEqualTo(past.getId());
    }

    @Test
    @DisplayName("후보가 아닌 날짜는 서버가 거절한다: 기간 밖, 다른 요일, 오늘, 둘 다 없음")
    void invalidDates() {
        rejected(wed, "CARRYOVER", null, j(29), "INVALID_CARRYOVER_TARGET");
        rejected(wed, "CARRYOVER", null, j(9), "INVALID_CARRYOVER_TARGET");
        rejected(wed, "CARRYOVER", null, j(3), "INVALID_CARRYOVER_TARGET");
        rejected(wed, "CARRYOVER", null, null, "INVALID_INPUT");
    }

    @Test
    @DisplayName("같은 날짜는 두 번 쓸 수 없다: 날짜 뒤 날짜, 날짜 뒤 id, id 뒤 날짜")
    void sameDateTwice() {
        Activity thu = regular(groupOn(DayOfWeek.THU), j(4));
        Activity past = regular(mon13, j(1));
        carry(wed, null, j(8));
        today(j(4));
        assertThat(planned(thu)).containsExactly(j(1), j(15), j(22));
        rejected(thu, "CARRYOVER", null, j(8), "INVALID_CARRYOVER_TARGET");
        Activity mon8 = regular(mon13, j(8));
        rejected(thu, "CARRYOVER", mon8.getId(), null, "INVALID_CARRYOVER_TARGET");

        carry(thu, past.getId(), null);
        Activity fri = regular(groupOn(DayOfWeek.FRI), j(5));
        rejected(fri, "CARRYOVER", null, j(1), "INVALID_CARRYOVER_TARGET");
    }

    @Test
    @DisplayName("날짜 열이 생기기 전의 기록(날짜 null)도 이미 쓴 날로 본다")
    void legacyRowWithoutDate() {
        Activity past = regular(mon13, j(1));
        carry(wed, past.getId(), null);
        em.createNativeQuery("UPDATE participation SET carryover_target_date = NULL").executeUpdate();
        flushClear();

        Activity thu = regular(groupOn(DayOfWeek.THU), j(4));
        rejected(thu, "CARRYOVER", null, j(1), "INVALID_CARRYOVER_TARGET");
        assertThat(mine(wed).usedCarryoverDate()).isEqualTo(j(1));
        assertThat(participationRepository.findUserIdsWhoUsedCarryoverDate(j(1))).containsExactly(me.getId());
    }

    @Test
    @DisplayName("미리 쓴 날이 되면 내 조 활동은 정규 참여와 불참이 안 되고 이월과 타조참만 된다")
    void onUsedDay() {
        carry(wed, null, j(8));
        today(j(8));
        Activity mon8 = regular(mon13, j(8));
        rejected(mon8, "REGULAR", null, null, "INVALID_REQUEST");
        rejected(mon8, "ABSENT", null, null, "INVALID_REQUEST");
        service.participate(me.getId(), mon8.getId(), req("OTHER_GROUP", null, null));
        carry(mon8, null, j(15));
        assertThat(mine(mon8).getCarryoverTargetDate()).isEqualTo(j(15));
    }

    @Test
    @DisplayName("이월을 취소하거나 다른 응답으로 바꾸면 날짜가 풀려 다시 쓸 수 있고 정규 참여도 된다")
    void releasedAfterCancelOrChange() {
        carry(wed, null, j(8));
        service.participate(me.getId(), wed.getId(), req("OTHER_GROUP", null, null));
        flushClear();
        assertThat(mine(wed).getCarryoverTargetDate()).isNull();
        assertThat(planned(wed)).contains(j(8));

        carry(wed, null, j(8));
        carry(wed, null, j(15)); // 다른 날로 바꾸기
        assertThat(planned(wed)).containsExactly(j(8), j(22));
        service.cancelParticipation(me.getId(), wed.getId());
        flushClear();
        assertThat(planned(wed)).containsExactly(j(8), j(15), j(22));

        Activity mon8 = regular(mon13, j(8));
        service.participate(me.getId(), mon8.getId(), req("REGULAR", null, null));
    }

    @Test
    @DisplayName("이월한 뒤 그날이 자유활동, 취소, 학기 밖이 되거나 회차나 조가 바뀌어도 이월은 남고 충족도 그대로다")
    void staysValid() {
        carry(wed, null, j(8));
        GuaranteePeriod round = periodService.periodFor(j(3));

        freePeriod(j(8), j(8));
        assertStillUsed(round);
        assertThat(guaranteedOf(mon13, round)).isEqualTo(2); // 분모는 예전 규칙 그대로 줄어든다 (15, 22)

        Activity free = act(mon13, j(8), ActivityType.FREE, false);
        today(j(8));
        service.participate(me.getId(), free.getId(), req("FREE_ATTEND", null, null)); // 자유활동은 참여할 수 있다
        free.changeType(ActivityType.REGULAR);
        free.cancel(true);
        flushClear();
        assertStillUsed(round);

        semester(j(15), j(26));
        assertStillUsed(round);

        me = userRepository.findById(me.getId()).orElseThrow();
        me.assignGroup(mon15.getId());
        flushClear();
        assertStillUsed(round);
        // 같은 요일의 다른 조로 옮겨도 그 날짜는 쓴 날이다
        rejected(regular(mon15, j(8)), "REGULAR", null, null, "INVALID_REQUEST");

        roundRepository.deleteAll();
        round("짧아진 회차", j(1), j(5));
        flushClear();
        assertStillUsed(periodService.periodFor(j(3)));
    }

    private void assertStillUsed(GuaranteePeriod period) {
        flushClear();
        assertThat(mine(wed).usedCarryoverDate()).isEqualTo(j(8));
        assertThat(counter.fulfilled(List.of(me.getId()), List.of(period)).of(me.getId(), period)).isEqualTo(1);
        assertThat(participationRepository.findUsedCarryoverDates(me.getId(), j(8), j(8))).containsExactly(j(8));
    }

    @Test
    @DisplayName("오늘 활동 응답: 미리 쓴 날이면 버튼은 이월과 타조참이고, 내 이월에는 쓴 날짜가 나온다")
    void todayResponse() {
        LocalDate now = LocalDate.now();
        me.assignGroup(mon13.getId());
        Activity mineToday = regular(mon13, now);
        Activity other = regular(wed13, now);
        participationRepository.save(Participation.builder().activity(wed).user(me)
                .type(ParticipationType.CARRYOVER).carryoverTargetDate(now).build());
        participationRepository.save(Participation.builder().activity(other).user(me)
                .type(ParticipationType.CARRYOVER).carryoverTargetDate(j(22)).build());
        flushClear();

        var list = service.getTodayActivities(me.getId());
        assertThat(list).filteredOn(a -> a.getActivityId().equals(mineToday.getId())).singleElement()
                .satisfies(a -> assertThat(a.getAvailableButtons()).containsExactly("CARRYOVER", "OTHER_GROUP"));
        assertThat(list).filteredOn(a -> a.getActivityId().equals(other.getId())).singleElement().satisfies(a -> {
            assertThat(a.getMyParticipation().getTargetActivityId()).isNull();
            assertThat(a.getMyParticipation().getTargetDate()).isEqualTo(j(22));
        });
    }

    private com.smash.domain.group.Group groupOn(DayOfWeek day) {
        return groupRepository.save(com.smash.domain.group.Group.builder().dayOfWeek(day).timeSlot(TimeSlot.SLOT_13_15).build());
    }
}
