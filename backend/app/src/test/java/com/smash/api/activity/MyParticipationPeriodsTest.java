package com.smash.api.activity;

import com.smash.api.guarantee.GuaranteeTestBase;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.user.User;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;

/** /me/participations의 periods[]와 today (months[]는 MyParticipationServiceTest가 계속 고정한다) */
class MyParticipationPeriodsTest extends GuaranteeTestBase {

    MyParticipationService service;

    @BeforeEach
    void setUp() {
        service = new MyParticipationService(userRepository, activityRepository, participationRepository,
                groupRepository, periodService, counter);
    }

    private static LocalDate dec(int day) {
        return LocalDate.of(2026, 12, day);
    }

    @Test
    @DisplayName("periods[]는 요청 범위와 겹치는 모든 기간을 빈틈 없이 시작일 순서로 덮는다 (회차, 사이 구간, 회차)")
    void periodsCoverRequestedRange() {
        activateAllDays();
        round("11월 1차", d(11, 2), d(11, 27));
        round("11월 2차", d(11, 30), dec(18));
        User me = user("가", mon13);
        today(d(11, 1));

        var r = service.getMyParticipations(me.getId(), "2026-11-20", "2026-12-10");

        assertThat(r.getPeriods()).extracting(MyParticipationResponse.PeriodSummary::getKind)
                .containsExactly("ROUND", "CALENDAR", "ROUND");
        assertThat(r.getPeriods()).extracting(MyParticipationResponse.PeriodSummary::getStartDate)
                .containsExactly(d(11, 2), d(11, 28), d(11, 30));
        assertThat(r.getPeriods()).extracting(MyParticipationResponse.PeriodSummary::getEndDate)
                .containsExactly(d(11, 27), d(11, 29), dec(18));
        assertThat(r.getPeriods().get(0).getLabel()).isEqualTo("11월 1차");
        assertThat(r.getPeriods().get(0).getRoundId()).isNotNull();
        assertThat(r.getPeriods().get(1).getRoundId()).isNull();
        assertThat(r.getFrom()).isEqualTo(d(11, 20));
        assertThat(r.getTo()).isEqualTo(dec(10));
    }

    @Test
    @DisplayName("보장 횟수는 기간 전체의 고정 분모이고, 참여 횟수는 기간 전체의 REGULAR와 CARRYOVER다 (요청 범위에 일부만 걸쳐도)")
    void guaranteedAndParticipatedPerPeriod() {
        activateAllDays();
        round("11월 2차", d(11, 30), dec(18));
        var a = regular(mon13, d(11, 30));
        var b = regular(mon13, dec(7));
        regular(mon13, dec(14));
        User me = user("가", mon13);
        respond(me, a, ParticipationType.REGULAR);
        respond(me, b, ParticipationType.CARRYOVER);
        today(dec(8));

        var r = service.getMyParticipations(me.getId(), "2026-12-05", "2026-12-06");

        assertThat(r.getPeriods()).hasSize(1);
        var p = r.getPeriods().get(0);
        assertThat(p.getGuaranteedCount()).isEqualTo(3);
        assertThat(p.getParticipatedCount()).isEqualTo(2);
        assertThat(r.getItems()).isEmpty(); // 요청 범위(12/5~12/6)에는 활동이 없다
    }

    @Test
    @DisplayName("today는 서버 날짜(Asia/Seoul)다")
    void todayIsServerDate() {
        User me = user("가", mon13);
        today(d(11, 14));

        var r = service.getMyParticipations(me.getId(), "2026-11-01", "2026-11-30");

        assertThat(r.getToday()).isEqualTo(d(11, 14));
    }

    @Test
    @DisplayName("회차가 없으면 달력 월마다 하나씩 (months[]와 같은 달 수)")
    void noRounds_calendarMonths() {
        activateAllDays();
        User me = user("가", mon13);
        today(d(11, 1));

        var r = service.getMyParticipations(me.getId(), "2026-11-20", "2026-12-10");

        assertThat(r.getPeriods()).extracting(MyParticipationResponse.PeriodSummary::getLabel).containsExactly("11월", "12월");
        assertThat(r.getMonths()).hasSize(2);
        assertThat(r.getPeriods().get(0).getGuaranteedCount()).isEqualTo(5); // 11월 월요일 5회 (예측)
    }

    @Test
    @DisplayName("조가 없는 부원은 보장 0이다 (기간은 그대로 나온다)")
    void noGroup_zeroGuaranteed() {
        activateAllDays();
        round("11월 2차", d(11, 30), dec(18));
        User me = user("조없음", null);

        var r = service.getMyParticipations(me.getId(), "2026-12-01", "2026-12-10");

        assertThat(r.getPeriods()).hasSize(1);
        assertThat(r.getPeriods().get(0).getGuaranteedCount()).isZero();
        assertThat(r.getPeriods().get(0).getParticipatedCount()).isZero();
    }

    @Test
    @DisplayName("months[]는 회차와 상관없이 예전 방식(달력 월, 지금까지 생긴 행)이다")
    void monthsUnchangedByRounds() {
        activateAllDays();
        round("11월 2차", d(11, 30), dec(18));
        regular(mon13, d(11, 30));
        regular(mon13, dec(7));
        User me = user("가", mon13);
        today(dec(8));

        var r = service.getMyParticipations(me.getId(), "2026-11-25", "2026-12-10");

        assertThat(r.getMonths()).hasSize(2);
        assertThat(r.getMonths().get(0).getGuaranteedCount()).isEqualTo(1); // 11월: 11/30 행 하나
        assertThat(r.getMonths().get(1).getGuaranteedCount()).isEqualTo(1); // 12월: 12/7 행 하나
    }

    @Test
    @DisplayName("쿼리 수: 기간 수, 기록 수와 상관없이 같다")
    void queryCountIndependentOfPeriodsAndRecords() {
        activateAllDays();
        round("1차", d(11, 2), d(11, 27));
        User me = user("가", mon13);
        today(d(11, 1));
        Statistics stats = emf.unwrap(SessionFactory.class).getStatistics();
        service.getMyParticipations(me.getId(), "2026-11-01", "2026-11-30"); // 첫 호출의 준비 비용을 뺀다
        flushClear();
        stats.clear();
        service.getMyParticipations(me.getId(), "2026-11-01", "2026-11-30");
        long small = stats.getPrepareStatementCount();

        round("2차", d(11, 28), d(11, 28));
        round("3차", d(11, 30), d(11, 30));
        for (int i = 0; i < 7; i++) {
            respond(me, regular(mon13, d(11, 2).plusWeeks(i)), ParticipationType.REGULAR);
        }
        act(mon13, dec(21), ActivityType.FREE, false);
        flushClear();
        stats.clear();
        var r = service.getMyParticipations(me.getId(), "2026-11-01", "2026-11-30");
        long large = stats.getPrepareStatementCount();

        assertThat(small).isLessThan(20);
        assertThat(r.getPeriods().size()).isGreaterThanOrEqualTo(5); // 처음 3개에서 5개 이상으로
        // 기간이 3개에서 5개 이상으로, 기록이 0개에서 7개로 늘어도 쿼리는 늘지 않는다. (조는 기록에서 이미 읽혀 한 번 덜 읽을 수 있다)
        assertThat(large).isBetween(small - 1, small);
    }
}
