package com.smash.api.activity;

import com.smash.api.guarantee.GuaranteeTestBase;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityType;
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

/** 이월 후보의 범위는 "같은 보장 기간" (회차 안이면 그 회차, 아니면 회차가 덮지 않은 달력 구간) */
class CarryoverPeriodTest extends GuaranteeTestBase {

    ActivityService service;
    User me;

    @BeforeEach
    void setUp() {
        service = new ActivityService(activityRepository, participationRepository, userRepository,
                Mockito.mock(ActivityScheduler.class), periodService, groupRepository, counter);
        me = user("가", mon13);
        today(d(11, 1));
    }

    private static LocalDate dec(int day) {
        return LocalDate.of(2026, 12, day);
    }

    private List<LocalDate> candidateDates(Activity current) {
        return service.getCarryoverCandidates(me.getId(), current.getId()).stream()
                .map(CarryoverCandidateResponse::getDate).sorted().toList();
    }

    @Test
    @DisplayName("회차 안의 활동: 후보는 그 회차 기간 안의 내 조 활동뿐이다 (회차 앞 달의 활동, 회차 뒤의 같은 달 활동은 제외)")
    void insideRound_onlySameRound() {
        round("11월 2차", d(11, 30), dec(18));
        regular(mon13, d(11, 23)); // 회차 밖 (같은 11월)
        regular(mon13, d(11, 30));
        Activity current = regular(mon13, dec(7));
        regular(mon13, dec(14));
        regular(mon13, dec(21));   // 회차 뒤 (같은 12월)
        today(dec(7));

        assertThat(candidateDates(current)).containsExactly(d(11, 30), dec(14));
    }

    @Test
    @DisplayName("기간을 넘는 날은 후보에서 제외된다: 회차 마지막 주 활동에서도 다음 회차 첫 활동은 후보가 아니다")
    void crossingPeriodExcluded() {
        round("1차", d(11, 2), d(11, 27));
        round("2차", d(11, 30), dec(18));
        regular(mon13, d(11, 9));
        Activity current = regular(mon13, d(11, 23));
        regular(mon13, d(11, 30));
        regular(mon13, dec(7));
        today(d(11, 23));

        assertThat(candidateDates(current)).containsExactly(d(11, 9));
    }

    @Test
    @DisplayName("회차가 없으면 같은 달 안이다 (옛 규칙과 같다)")
    void noRounds_sameCalendarMonth() {
        regular(mon13, d(10, 26));
        regular(mon13, d(11, 2));
        Activity current = regular(mon13, d(11, 9));
        regular(mon13, d(11, 30));
        regular(mon13, dec(7));
        today(d(11, 9));

        assertThat(candidateDates(current)).containsExactly(d(11, 2), d(11, 30));
    }

    @Test
    @DisplayName("회차가 덮지 않은 구간의 활동: 달 안에서 회차에 잘린 연속 구간만 후보다 (11/21~11/30)")
    void calendarGap_cutByRound() {
        round("중간", d(11, 10), d(11, 20));
        regular(mon13, d(11, 2));   // 회차 앞 구간
        regular(mon13, d(11, 16));  // 회차 안
        Activity current = regular(mon13, d(11, 23));
        regular(mon13, d(11, 30));
        today(d(11, 23));

        assertThat(candidateDates(current)).containsExactly(d(11, 30));
    }

    @Test
    @DisplayName("회차의 시작일과 종료일 당일 활동은 후보에 들어간다 (양 끝 포함)")
    void roundEndsIncluded() {
        round("월~월", d(11, 2), d(11, 16));
        regular(mon13, d(11, 2));
        Activity current = regular(mon13, d(11, 9));
        regular(mon13, d(11, 16));
        regular(mon13, d(11, 23));
        today(d(11, 9));

        assertThat(candidateDates(current)).containsExactly(d(11, 2), d(11, 16));
    }

    @Test
    @DisplayName("자유활동 날, 취소된 날, 이미 쓴 날, 이미 정규 참여한 날은 기간 안이어도 계속 빠진다 (기존 규칙 유지)")
    void existingExclusionsStillApply() {
        round("11월 2차", d(11, 30), dec(18));
        var attended = regular(mon13, d(11, 30));
        Activity current = regular(mon13, dec(7));
        var usedTarget = act(mon13, dec(14), ActivityType.REGULAR, false);
        respond(me, attended, ParticipationType.REGULAR);
        // 12/14는 이미 다른 활동의 이월 대상으로 쓴 날
        var other = regular(wed13, dec(9));
        participationRepository.save(com.smash.domain.participation.Participation.builder()
                .activity(other).user(me).type(ParticipationType.CARRYOVER).carryoverTarget(usedTarget).build());
        today(dec(7));

        assertThat(candidateDates(current)).isEmpty();
        assertThat(act(wed13, dec(16), ActivityType.FREE, false).getId()).isNotNull();
    }

    @Test
    @DisplayName("FUTURE와 PAST_ABSENT 상태는 그대로다 (응답 모양 불변)")
    void statusesUnchanged() {
        round("11월 2차", d(11, 30), dec(18));
        var past = regular(mon13, d(11, 30));
        Activity current = regular(mon13, dec(7));
        var future = regular(mon13, dec(14));
        today(dec(7));

        var result = service.getCarryoverCandidates(me.getId(), current.getId());

        assertThat(result).filteredOn(c -> c.getTargetActivityId().equals(past.getId()))
                .singleElement().satisfies(c -> assertThat(c.getStatus()).isEqualTo("PAST_ABSENT"));
        assertThat(result).filteredOn(c -> c.getTargetActivityId().equals(future.getId()))
                .singleElement().satisfies(c -> assertThat(c.getStatus()).isEqualTo("FUTURE"));
    }
}
