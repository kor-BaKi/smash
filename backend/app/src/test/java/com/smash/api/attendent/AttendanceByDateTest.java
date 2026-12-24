package com.smash.api.attendent;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import com.smash.api.guarantee.GuaranteeTestBase;
import com.smash.api.guarantee.PeriodKind;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

import java.time.LocalDate;
import java.time.LocalDateTime;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/** 임원 출석 현황의 date 경로 (고정 분모, remaining, isFinalShortfall, period) */
class AttendanceByDateTest extends GuaranteeTestBase {

    AttendanceService service;

    @BeforeEach
    void setUp() {
        service = new AttendanceService(groupRepository, userRepository, activityRepository,
                participationRepository, periodService, counter);
    }

    private static LocalDate dec(int day) {
        return LocalDate.of(2026, 12, day);
    }

    private static void assertCode(Throwable t, String code) {
        assertThat(t).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) t).getCode()).isEqualTo(code);
    }

    /** 11/30~12/18 회차, 월 1-3시 조에 활동 행 3개(11/30, 12/7, 12/14), 부원 "가"는 1회 참여 */
    private User scenario() {
        activateAllDays();
        round("11월 2차", d(11, 30), dec(18));
        var a = regular(mon13, d(11, 30));
        regular(mon13, dec(7));
        regular(mon13, dec(14));
        User u = user("가", mon13);
        respond(u, a, ParticipationType.REGULAR);
        return u;
    }

    @Test
    @DisplayName("date 경로: 회차의 고정 분모 3, 기간 정보, remaining이 나온다 (기간 중이면 isFinalShortfall=false)")
    void attendance_duringPeriod() {
        User u = scenario();
        today(dec(8));

        var r = service.getAttendanceByDate(mon13.getId(), "2026-12-07");

        assertThat(r.getGuaranteedCount()).isEqualTo(3);
        assertThat(r.getYear()).isEqualTo(2026);
        assertThat(r.getMonth()).isEqualTo(12);
        assertThat(r.getPeriod().getKind()).isEqualTo(PeriodKind.ROUND);
        assertThat(r.getPeriod().getStartDate()).isEqualTo(d(11, 30));
        assertThat(r.getPeriod().getEndDate()).isEqualTo(dec(18));
        assertThat(r.getPeriod().getLabel()).isEqualTo("11월 2차");
        assertThat(r.getPeriod().getRoundId()).isNotNull();
        assertThat(r.getPeriod().isEnded()).isFalse();
        var m = r.getMembers().get(0);
        assertThat(m.getUserId()).isEqualTo(u.getId());
        assertThat(m.getFulfilled()).isEqualTo(1);
        assertThat(m.getGuaranteed()).isEqualTo(3);
        assertThat(m.getShortfall()).isEqualTo(2);
        assertThat(m.getIsShortfall()).isTrue();
        assertThat(m.getRemaining()).isEqualTo(2);
        assertThat(m.getIsFinalShortfall()).isFalse();
    }

    @Test
    @DisplayName("isFinalShortfall: 종료일 당일까지는 false, 다음 날부터 true (remaining > 0일 때만)")
    void attendance_finalShortfallOnlyAfterEnd() {
        scenario();
        User done = user("충족", mon13);
        for (var a : activityRepository.findAll()) {
            respond(done, a, ParticipationType.REGULAR);
        }

        today(dec(18)); // 종료일 당일
        var onLastDay = service.getAttendanceByDate(mon13.getId(), "2026-12-14");
        today(dec(19));
        var after = service.getAttendanceByDate(mon13.getId(), "2026-12-14");

        assertThat(onLastDay.getPeriod().isEnded()).isFalse();
        assertThat(onLastDay.getMembers()).allSatisfy(m -> assertThat(m.getIsFinalShortfall()).isFalse());
        assertThat(after.getPeriod().isEnded()).isTrue();
        var byName = after.getMembers().stream().collect(java.util.stream.Collectors.toMap(m -> m.getName(), m -> m));
        assertThat(byName.get("가").getIsFinalShortfall()).isTrue();
        assertThat(byName.get("충족").getRemaining()).isZero();
        assertThat(byName.get("충족").getIsFinalShortfall()).isFalse();
    }

    @Test
    @DisplayName("remaining은 max(0, 보장 - 충족)이라 초과 충족이어도 음수가 되지 않는다")
    void attendance_remainingNeverNegative() {
        activateAllDays();
        round("짧은 회차", d(11, 30), d(11, 30)); // 월요일 하루
        var a = regular(mon13, d(11, 30));
        User u = user("가", mon13);
        respond(u, a, ParticipationType.REGULAR);
        today(dec(5));

        var m = service.getAttendanceByDate(mon13.getId(), "2026-11-30").getMembers().get(0);

        assertThat(m.getRemaining()).isZero();
        assertThat(m.getIsFinalShortfall()).isFalse();
    }

    @Test
    @DisplayName("회차가 하나도 없어도 정상이다: 달력 월 전체가 기간(CALENDAR)이다")
    void attendance_noRounds() {
        activateAllDays();
        regular(mon13, d(11, 2));
        User u = user("가", mon13);
        today(d(11, 10));

        var r = service.getAttendanceByDate(mon13.getId(), "2026-11-15");

        assertThat(r.getPeriod().getKind()).isEqualTo(PeriodKind.CALENDAR);
        assertThat(r.getPeriod().getRoundId()).isNull();
        assertThat(r.getPeriod().getStartDate()).isEqualTo(d(11, 1));
        assertThat(r.getPeriod().getEndDate()).isEqualTo(d(11, 30));
        assertThat(r.getGuaranteedCount()).isEqualTo(4); // 11/2(행), 11/16, 11/23, 11/30(예측). 11/9는 오늘 이전이고 행이 없다
        assertThat(r.getMembers().get(0).getRemaining()).isEqualTo(4);
        assertThat(u.getId()).isNotNull();
    }

    @Test
    @DisplayName("끝난 기간은 period.ended=true이고 분모는 남아 있는 활동 행 기준 (끝난 뒤에는 예측하지 않는다)")
    void attendance_endedPeriod() {
        activateAllDays();
        regular(mon13, d(10, 5));
        regular(mon13, d(10, 12));
        user("가", mon13);
        today(d(11, 3));

        var r = service.getAttendanceByDate(mon13.getId(), "2026-10-20");

        assertThat(r.getPeriod().isEnded()).isTrue();
        assertThat(r.getGuaranteedCount()).isEqualTo(2);
        assertThat(r.getMembers().get(0).getIsFinalShortfall()).isTrue();
    }

    @Test
    @DisplayName("date 형식이 틀리면 INVALID_INPUT, 없는 조는 RESOURCE_NOT_FOUND")
    void attendance_errors() {
        assertCode(catchThrowable(() -> service.getAttendanceByDate(mon13.getId(), "2026/12/07")), "INVALID_INPUT");
        assertCode(catchThrowable(() -> service.getAttendanceByDate(mon13.getId(), "")), "INVALID_INPUT");
        assertCode(catchThrowable(() -> service.getAttendanceByDate(9999L, "2026-12-07")), "RESOURCE_NOT_FOUND");
        assertCode(catchThrowable(() -> service.getShortfallByDate("x")), "INVALID_INPUT");
        assertCode(catchThrowable(() -> service.getOtherGroupByDate("2026-13-40")), "INVALID_INPUT");
    }

    @Test
    @DisplayName("year/month 경로는 새 필드가 없고 이전과 같다 (응답 JSON에 period, remaining, isFinalShortfall 키가 없다)")
    void oldPath_noNewKeys() throws Exception {
        scenario();
        ObjectMapper mapper = new ObjectMapper().registerModule(new JavaTimeModule());

        JsonNode attendance = mapper.valueToTree(service.getAttendance(mon13.getId(), 2026, 12));
        JsonNode shortfall = mapper.valueToTree(service.getShortfall(2026, 12));
        JsonNode other = mapper.valueToTree(service.getOtherGroup(2026, 12));

        assertThat(attendance.has("period")).isFalse();
        assertThat(attendance.get("members").get(0).has("remaining")).isFalse();
        assertThat(attendance.get("members").get(0).has("isFinalShortfall")).isFalse();
        assertThat(attendance.get("members").get(0).has("isShortfall")).isTrue();
        assertThat(shortfall.get(0).has("period")).isFalse();
        assertThat(shortfall.get(0).has("remaining")).isFalse();
        assertThat(shortfall.get(0).has("isFinalShortfall")).isFalse();
        assertThat(other.isArray()).isTrue();
    }

    @Test
    @DisplayName("date 경로 JSON에는 period, remaining, isFinalShortfall이 있고 기존 필드도 그대로 있다")
    void datePath_jsonKeys() throws Exception {
        scenario();
        today(dec(8));
        ObjectMapper mapper = new ObjectMapper().registerModule(new JavaTimeModule());

        JsonNode node = mapper.valueToTree(service.getAttendanceByDate(mon13.getId(), "2026-12-07"));

        assertThat(node.get("period").get("kind").asText()).isEqualTo("ROUND");
        assertThat(node.get("period").get("ended").asBoolean()).isFalse();
        var member = node.get("members").get(0);
        for (String key : new String[]{"userId", "name", "fulfilled", "guaranteed", "shortfall", "isShortfall", "remaining", "isFinalShortfall"}) {
            assertThat(member.has(key)).as(key).isTrue();
        }
        for (String key : new String[]{"groupId", "groupLabel", "year", "month", "guaranteedCount", "members"}) {
            assertThat(node.has(key)).as(key).isTrue();
        }
    }

    // ---------------------------------------------------------------- 미달 부원

    @Test
    @DisplayName("미달 부원(date): 기간 중에는 isFinalShortfall=false, 끝난 뒤에는 true. 충족한 부원은 없다")
    void shortfall_byDate() {
        User u = scenario();
        User done = user("충족", mon13);
        for (var a : activityRepository.findAll()) {
            respond(done, a, ParticipationType.REGULAR);
        }
        user("조없음", null);

        today(dec(8));
        var during = service.getShortfallByDate("2026-12-07");
        today(dec(19));
        var after = service.getShortfallByDate("2026-12-07");

        assertThat(during).extracting(ShortfallResponse::getName).containsExactly("가");
        var s = during.get(0);
        assertThat(s.getUserId()).isEqualTo(u.getId());
        assertThat(s.getGroupLabel()).isEqualTo("월 1-3시");
        assertThat(s.getGuaranteed()).isEqualTo(3);
        assertThat(s.getFulfilled()).isEqualTo(1);
        assertThat(s.getShortfall()).isEqualTo(2);
        assertThat(s.getRemaining()).isEqualTo(2);
        assertThat(s.getIsFinalShortfall()).isFalse();
        assertThat(s.getPeriod().getKind()).isEqualTo(PeriodKind.ROUND);
        assertThat(after.get(0).getIsFinalShortfall()).isTrue();
        assertThat(after.get(0).getPeriod().isEnded()).isTrue();
    }

    @Test
    @DisplayName("미달 부원(date): 회차가 0개여도 달력 월 기준으로 정상 동작한다")
    void shortfall_noRounds() {
        activateAllDays();
        regular(mon13, d(11, 2));
        user("가", mon13);
        today(d(11, 3));

        var result = service.getShortfallByDate("2026-11-20");

        assertThat(result).hasSize(1);
        assertThat(result.get(0).getGuaranteed()).isEqualTo(5); // 11/2(행), 11/9, 11/16, 11/23, 11/30 (오늘 11/3 이후는 예측)
        assertThat(result.get(0).getPeriod().getKind()).isEqualTo(PeriodKind.CALENDAR);
    }

    @Test
    @DisplayName("date 경로도 활동 중(ACTIVE)이고 삭제되지 않은 부원만 나온다 (조별 현황, 미달 목록)")
    void byDate_activeOnly() {
        scenario();
        for (Status status : new Status[]{Status.PENDING, Status.REJECTED}) {
            User u = user(status.name(), mon13);
            ReflectionTestUtils.setField(u, "status", status);
        }
        ReflectionTestUtils.setField(user("삭제", mon13), "deletedAt", LocalDateTime.now());
        flushClear();
        today(dec(8));

        assertThat(service.getAttendanceByDate(mon13.getId(), "2026-12-07").getMembers())
                .extracting(AttendanceResponse.MemberAttendance::getName).containsExactly("가");
        assertThat(service.getShortfallByDate("2026-12-07"))
                .extracting(ShortfallResponse::getName).containsExactly("가");
    }

    // ---------------------------------------------------------------- 타조참

    @Test
    @DisplayName("타조참(date): 보장 기간 안의 타조참만 나오고, 기간 밖과 취소된 활동은 제외한다")
    void otherGroup_byDate() {
        activateAllDays();
        round("11월 2차", d(11, 30), dec(18));
        var inPeriod = regular(wed13, dec(2));
        var inPeriod2 = regular(wed13, dec(9));
        var before = regular(wed13, d(11, 25));
        var cancelled = act(wed13, dec(16), ActivityType.REGULAR, true);
        User u = user("가", mon13);
        respond(u, inPeriod, ParticipationType.OTHER_GROUP);
        respond(u, inPeriod2, ParticipationType.OTHER_GROUP);
        respond(u, before, ParticipationType.OTHER_GROUP);
        respond(u, cancelled, ParticipationType.OTHER_GROUP);

        var result = service.getOtherGroupByDate("2026-12-07");

        assertThat(result).hasSize(1);
        assertThat(result.get(0).getCount()).isEqualTo(2);
        assertThat(result.get(0).getPeriod().getLabel()).isEqualTo("11월 2차");
        assertThat(result.get(0).getActivities()).extracting(OtherGroupResponse.ActivityInfo::getDate)
                .containsExactlyInAnyOrder(dec(2), dec(9));
    }

    // ---------------------------------------------------------------- 쿼리 수

    @Test
    @DisplayName("쿼리 수: 부원, 조 수가 늘어도 date 경로의 쿼리 수가 같다 (미달 부원, 출석 현황, 타조참)")
    void queryCountConstant() {
        activateAllDays();
        round("11월 2차", d(11, 30), dec(18));
        regular(mon13, d(11, 30));
        regular(wed13, dec(2));
        User first = user("첫째", mon13);
        respond(first, regular(wed13, dec(9)), ParticipationType.OTHER_GROUP);
        Statistics stats = emf.unwrap(SessionFactory.class).getStatistics();
        today(dec(8));
        flushClear();
        stats.clear();
        service.getShortfallByDate("2026-12-07");
        long shortSmall = stats.getPrepareStatementCount();
        flushClear();
        stats.clear();
        service.getAttendanceByDate(mon13.getId(), "2026-12-07");
        long attSmall = stats.getPrepareStatementCount();
        flushClear();
        stats.clear();
        service.getOtherGroupByDate("2026-12-07");
        long otherSmall = stats.getPrepareStatementCount();

        for (int i = 0; i < 4; i++) {
            Group g = groupRepository.save(Group.builder()
                    .dayOfWeek(DayOfWeek.values()[i + 1]).timeSlot(TimeSlot.SLOT_15_17).build());
            var activity = regular(g, dec(14 + i));
            for (int k = 0; k < 6; k++) {
                User u = user("부원" + i + "-" + k, k % 2 == 0 ? g : mon13);
                respond(u, activity, ParticipationType.OTHER_GROUP);
            }
        }
        flushClear();
        stats.clear();
        var shortBig = service.getShortfallByDate("2026-12-07");
        long shortLarge = stats.getPrepareStatementCount();
        flushClear();
        stats.clear();
        var attBig = service.getAttendanceByDate(mon13.getId(), "2026-12-07");
        long attLarge = stats.getPrepareStatementCount();
        flushClear();
        stats.clear();
        var otherBig = service.getOtherGroupByDate("2026-12-07");
        long otherLarge = stats.getPrepareStatementCount();

        assertThat(shortBig.size()).isGreaterThan(10);
        assertThat(attBig.getMembers().size()).isGreaterThan(8);
        assertThat(otherBig.size()).isGreaterThan(10);
        assertThat(shortLarge).isEqualTo(shortSmall);
        assertThat(attLarge).isEqualTo(attSmall);
        assertThat(otherLarge).isEqualTo(otherSmall);
    }
}
