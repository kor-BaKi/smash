package com.smash.api.guarantee;

import com.smash.domain.activity.ActivityType;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.user.User;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/** 고정 분모(보장 횟수)와 충족 횟수 */
class GuaranteeCounterTest extends GuaranteeTestBase {

    private static LocalDate dec(int day) {
        return LocalDate.of(2026, 12, day);
    }

    @Test
    @DisplayName("회차 시작 전에도 11/30~12/18 회차의 월요일은 3회다 (11/30, 12/7, 12/14 예측)")
    void beforeRound_forecastThree() {
        activateAllDays();
        var period = decRound();
        today(d(11, 20));

        assertThat(guaranteedOf(mon13, period)).isEqualTo(3);
        assertThat(guaranteedOf(wed13, period)).isEqualTo(3); // 12/2, 12/9, 12/16
    }

    @Test
    @DisplayName("회차 중간에 분모가 변하지 않는다: 활동 행이 하나씩 생겨도(스케줄러가 매일 만든다) 오늘이 지나도 3 그대로")
    void denominatorFixedAsRowsAreCreated() {
        activateAllDays();
        var period = decRound();

        today(d(11, 29));
        int before = guaranteedOf(mon13, period);          // 행이 하나도 없음
        regular(mon13, d(11, 30));
        today(d(11, 30));
        int day1 = guaranteedOf(mon13, period);            // 행 1개 + 예측 2개
        regular(mon13, dec(7));
        today(dec(7));
        int day2 = guaranteedOf(mon13, period);            // 행 2개 + 예측 1개
        regular(mon13, dec(14));
        today(dec(14));
        int day3 = guaranteedOf(mon13, period);            // 행 3개
        today(dec(19));
        int after = guaranteedOf(mon13, period);           // 기간이 끝난 뒤

        assertThat(List.of(before, day1, day2, day3, after)).containsOnly(3);
    }

    @Test
    @DisplayName("옛 방식(달력 월의 지금까지 생긴 행 수)은 진행 중에는 커진다: 새 분모와 다른 것이 정상이다")
    void oldCountGrowsButNewDoesNot() {
        activateAllDays();
        today(d(11, 10));
        regular(mon13, d(11, 2));
        regular(mon13, d(11, 9));
        var period = periodService.periodFor(d(11, 10)); // 회차 없음 → 11월 전체

        int old = activityRepository.countRegularActivitiesByGroupAndMonth(mon13.getId(), d(11, 1), d(11, 30));
        int fixed = guaranteedOf(mon13, period);

        assertThat(old).isEqualTo(2);
        assertThat(fixed).isEqualTo(5); // 11/2, 9 (행) + 11/16, 23, 30 (예측)
        regular(mon13, d(11, 16));
        assertThat(activityRepository.countRegularActivitiesByGroupAndMonth(mon13.getId(), d(11, 1), d(11, 30))).isEqualTo(3);
        assertThat(guaranteedOf(mon13, period)).isEqualTo(5);
    }

    @Test
    @DisplayName("동치: 이미 끝난 달력 월(회차 없음)에 모든 행이 있으면 옛 분모와 새 분모가 같다 (취소와 자유활동 행 포함)")
    void endedCalendarMonth_equalsOldDenominator() {
        activateAllDays();
        regular(mon13, d(10, 5));
        regular(mon13, d(10, 12));
        act(mon13, d(10, 19), ActivityType.FREE, false);
        act(mon13, d(10, 26), ActivityType.REGULAR, true);
        today(d(11, 3));
        var period = periodService.periodFor(d(10, 15));

        int old = activityRepository.countRegularActivitiesByGroupAndMonth(mon13.getId(), d(10, 1), d(10, 31));

        assertThat(guaranteedOf(mon13, period)).isEqualTo(old).isEqualTo(2);
    }

    @Test
    @DisplayName("동치: 끝난 달에 행이 없는 날은 옛 방식과 새 방식 모두 세지 않는다 (오늘 이전, 행 없음)")
    void endedMonth_missingRowsNotCounted() {
        activateAllDays();
        regular(mon13, d(10, 5));
        today(d(11, 3));
        var period = periodService.periodFor(d(10, 15));

        assertThat(guaranteedOf(mon13, period))
                .isEqualTo(activityRepository.countRegularActivitiesByGroupAndMonth(mon13.getId(), d(10, 1), d(10, 31)))
                .isEqualTo(1);
    }

    @Test
    @DisplayName("자유활동을 나중에 등록하면 줄어든다: 행이 FREE로 바뀌면 센 값에서 빠진다")
    void laterFreePeriod_reducesViaRow() {
        activateAllDays();
        var period = decRound();
        var a = regular(mon13, d(11, 30));
        var b = regular(mon13, dec(7));
        regular(mon13, dec(14));
        today(dec(1));
        assertThat(guaranteedOf(mon13, period)).isEqualTo(3);

        b.changeType(ActivityType.FREE);
        activityRepository.save(b);
        flushClear();

        assertThat(guaranteedOf(mon13, period)).isEqualTo(2);
        assertThat(a.getId()).isNotNull();
    }

    @Test
    @DisplayName("자유활동 기간 안의 날짜: FREE 행은 세지 않고, 정규 행이 남아 있으면 센다 (행이 우선)")
    void freePeriodDates_rowDecides() {
        activateAllDays();
        var period = decRound();
        freePeriod(dec(7), dec(8));
        act(mon13, dec(7), ActivityType.FREE, false);
        regular(mon13, d(11, 30));
        today(dec(10));

        assertThat(guaranteedOf(mon13, period)).isEqualTo(2); // 11/30(행), 12/14(예측). 12/7은 자유활동 행

        act(wed13, dec(9), ActivityType.REGULAR, false); // 수요일 12/9는 자유활동 기간 밖
        assertThat(guaranteedOf(wed13, period)).isEqualTo(2); // 12/9(행), 12/16(예측)
        var freeDayRegular = act(wed13, dec(2), ActivityType.REGULAR, false);
        freePeriod(dec(2), dec(2));
        assertThat(freeDayRegular.getId()).isNotNull();
        assertThat(guaranteedOf(wed13, period)).isEqualTo(3); // 12/2는 자유활동 기간이지만 정규 행이 있어 센다
    }

    @Test
    @DisplayName("자유활동 기간의 미래 날짜는 행이 없으면 예측에서 빠진다")
    void futureFreePeriod_excludedFromForecast() {
        activateAllDays();
        var period = decRound();
        freePeriod(dec(7), dec(8));
        today(d(11, 20));

        assertThat(guaranteedOf(mon13, period)).isEqualTo(2); // 11/30, 12/14
    }

    @Test
    @DisplayName("취소된 활동은 센 값에서 빠지고, 취소된 날은 예측으로 되살리지 않는다")
    void cancelled_excluded() {
        activateAllDays();
        var period = decRound();
        regular(mon13, d(11, 30));
        act(mon13, dec(7), ActivityType.REGULAR, true);
        today(d(11, 20));

        assertThat(guaranteedOf(mon13, period)).isEqualTo(2); // 11/30(행), 12/14(예측). 12/7은 취소 행
    }

    @Test
    @DisplayName("학기 밖 날짜는 어떤 경우에도 세지 않는다 (행이 있어도, 예측도)")
    void outOfSemester_neverCounted() {
        activateAllDays();
        var period = decRound();
        semester(d(9, 1), dec(10)); // 12/14는 학기 밖
        regular(mon13, dec(14));    // 행이 있어도
        today(d(11, 20));

        assertThat(guaranteedOf(mon13, period)).isEqualTo(2); // 11/30, 12/7
    }

    @Test
    @DisplayName("학기가 하나도 등록되지 않았으면 학기 조건 없이 센다")
    void noSemester_noRestriction() {
        activateAllDays();
        var period = decRound();
        today(d(11, 20));

        assertThat(guaranteedOf(mon13, period)).isEqualTo(3);
    }

    @Test
    @DisplayName("일정이 꺼진 요일은 예측하지 않는다 (이미 있는 정규 행은 그대로 센다)")
    void inactiveWeekday_noForecast() {
        schedule(com.smash.domain.group.DayOfWeek.MON, false);
        schedule(com.smash.domain.group.DayOfWeek.WED, true);
        var period = decRound();
        today(d(11, 20));

        assertThat(guaranteedOf(mon13, period)).isZero();
        assertThat(guaranteedOf(wed13, period)).isEqualTo(3);

        regular(mon13, dec(7));
        assertThat(guaranteedOf(mon13, period)).isEqualTo(1);
    }

    @Test
    @DisplayName("오늘과 오늘 이전 중 행이 없는 날은 세지 않는다 (오늘 활동은 자정에 이미 만들어진다). 내일부터는 예측으로 센다")
    void pastOrTodayWithoutRow_notCounted() {
        activateAllDays();
        var period = decRound();
        regular(mon13, dec(7));
        today(dec(10)); // 11/30은 행 없는 과거

        assertThat(guaranteedOf(mon13, period)).isEqualTo(2); // 12/7(행), 12/14(예측)

        today(dec(13)); // 하루 전까지는 예측
        assertThat(guaranteedOf(mon13, period)).isEqualTo(2);
        today(dec(14)); // 12/14 당일, 행 없음 → 활동이 없는 날
        assertThat(guaranteedOf(mon13, period)).isEqualTo(1);
        today(dec(15));
        assertThat(guaranteedOf(mon13, period)).isEqualTo(1);
    }

    @Test
    @DisplayName("같은 요일의 두 조는 활동 행이 따로이고 예측은 같다")
    void sameWeekdayTwoGroups_independentRows() {
        activateAllDays();
        var period = decRound();
        regular(mon13, d(11, 30));
        act(mon15, d(11, 30), ActivityType.REGULAR, true);
        today(d(11, 30));

        var result = counter.guaranteed(List.of(mon13, mon15), List.of(period));

        assertThat(result.of(mon13.getId(), period)).isEqualTo(3);
        assertThat(result.of(mon15.getId(), period)).isEqualTo(2);
    }

    @Test
    @DisplayName("조가 없으면 보장은 0이다")
    void noGroup_zero() {
        activateAllDays();
        var period = decRound();

        assertThat(counter.guaranteed(List.of(), List.of(period)).of(null, period)).isZero();
        assertThat(counter.guaranteed(List.of(mon13), List.of(period)).of(null, period)).isZero();
    }

    @Test
    @DisplayName("달력 구간도 같은 규칙이다: 회차 없는 11월은 월요일 5회 (11/2~11/30), 앞뒤가 잘린 구간은 그 안만")
    void calendarPeriods() {
        activateAllDays();
        today(d(11, 1));
        assertThat(guaranteedOf(mon13, periodService.periodFor(d(11, 15)))).isEqualTo(5);

        round("중간", d(11, 10), d(11, 20));
        assertThat(guaranteedOf(mon13, periodService.periodFor(d(11, 5)))).isEqualTo(2);  // 11/2, 11/9
        assertThat(guaranteedOf(mon13, periodService.periodFor(d(11, 25)))).isEqualTo(2);  // 11/23, 11/30
        assertThat(guaranteedOf(mon13, periodService.periodFor(d(11, 15)))).isEqualTo(1);  // 11/16
    }

    @Test
    @DisplayName("회차 경계: 시작일과 종료일 당일 활동도 센다")
    void roundEndsInclusive() {
        activateAllDays();
        round("월~월", d(11, 2), d(11, 16)); // 월요일 11/2, 9, 16
        var period = periodService.periodFor(d(11, 10));
        today(d(11, 1));

        assertThat(guaranteedOf(mon13, period)).isEqualTo(3);
    }

    @Test
    @DisplayName("여러 기간을 한 번에 계산해도 각각 따로다")
    void multiplePeriodsAtOnce() {
        activateAllDays();
        round("11월 1차", d(11, 2), d(11, 27));
        round("11월 2차", d(11, 30), dec(18));
        today(d(11, 1));
        var periods = periodService.periodsCovering(d(11, 2), dec(18));

        var result = counter.guaranteed(List.of(mon13), periods);

        assertThat(periods).hasSize(3);
        assertThat(result.of(mon13.getId(), periods.get(0))).isEqualTo(4);
        assertThat(result.of(mon13.getId(), periods.get(1))).isZero(); // 11/28~29 주말
        assertThat(result.of(mon13.getId(), periods.get(2))).isEqualTo(3);
    }

    // ---------------------------------------------------------------- 충족

    @Test
    @DisplayName("충족: 기간 안의 REGULAR와 CARRYOVER만, 취소된 활동과 다른 응답 타입은 뺀다")
    void fulfilled_countsRegularAndCarryoverOnly() {
        activateAllDays();
        var period = decRound();
        User u = user("가", mon13);
        respond(u, regular(mon13, d(11, 30)), ParticipationType.REGULAR);
        respond(u, regular(mon13, dec(7)), ParticipationType.CARRYOVER);
        respond(u, regular(mon13, dec(14)), ParticipationType.ABSENT);
        respond(u, act(mon13, dec(15), ActivityType.REGULAR, true), ParticipationType.REGULAR);
        respond(u, regular(wed13, dec(16)), ParticipationType.OTHER_GROUP);

        assertThat(counter.fulfilled(List.of(u.getId()), List.of(period)).of(u.getId(), period)).isEqualTo(2);
    }

    @Test
    @DisplayName("충족: 회차 경계에 걸친 응답은 날짜가 속한 기간 한 곳에만 센다")
    void fulfilled_splitByPeriod() {
        activateAllDays();
        round("1차", d(11, 2), d(11, 27));
        round("2차", d(11, 30), dec(18));
        var periods = periodService.periodsCovering(d(11, 2), dec(18));
        User u = user("가", mon13);
        respond(u, regular(mon13, d(11, 2)), ParticipationType.REGULAR);   // 1차 첫날
        respond(u, regular(mon13, d(11, 23)), ParticipationType.REGULAR);  // 1차
        respond(u, regular(mon13, d(11, 30)), ParticipationType.REGULAR);  // 2차 첫날
        respond(u, regular(mon13, dec(14)), ParticipationType.REGULAR);    // 2차

        var f = counter.fulfilled(List.of(u.getId()), periods);

        assertThat(f.of(u.getId(), periods.get(0))).isEqualTo(2);
        assertThat(f.of(u.getId(), periods.get(1))).isZero();
        assertThat(f.of(u.getId(), periods.get(2))).isEqualTo(2);
    }

    @Test
    @DisplayName("충족: 기록이 없는 부원은 0")
    void fulfilled_none() {
        var period = decRound();
        User u = user("가", mon13);

        assertThat(counter.fulfilled(List.of(u.getId()), List.of(period)).of(u.getId(), period)).isZero();
        assertThat(counter.fulfilled(List.of(), List.of(period)).of(1L, period)).isZero();
    }
}
