package com.smash.api.attendent;

import com.smash.api.guarantee.GuaranteeCounter;
import com.smash.api.guarantee.GuaranteePeriodService;
import com.smash.api.semester.SemesterService;
import com.smash.api.guarantee.GuaranteeCounter;
import com.smash.api.guarantee.GuaranteePeriodService;
import com.smash.api.semester.SemesterService;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.activity.CreatedBy;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;

import java.time.DateTimeException;
import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 변경 전 AttendanceService의 동작을 고정하는 특성 테스트 (진짜 쿼리, H2).
 * 이 PR이 year/month 경로를 바꾸지 않는다는 근거이므로, 변경 뒤에도 같은 기대값으로 통과해야 한다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({AttendanceService.class, GuaranteePeriodService.class, GuaranteeCounter.class, SemesterService.class,
        com.smash.config.ClockConfig.class})
class AttendanceCharacterizationTest {

    @Autowired AttendanceService service;
    @Autowired GroupRepository groupRepository;
    @Autowired UserRepository userRepository;
    @Autowired ActivityRepository activityRepository;
    @Autowired ParticipationRepository participationRepository;
    @Autowired jakarta.persistence.EntityManager em;

    Group mon;
    Group wed;
    int seq = 0;

    @BeforeEach
    void setUp() {
        mon = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_13_15).build());
        wed = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.WED).timeSlot(TimeSlot.SLOT_15_17).build());
    }

    private User user(String name, Group g, Status status) {
        seq++;
        User u = User.builder().studentNo("2026" + String.format("%04d", seq)).name(name).password("x")
                .department("학과").phone("010").role(Role.MEMBER).status(status).build();
        if (g != null) {
            u.assignGroup(g.getId());
        }
        return userRepository.save(u);
    }

    /** 상태는 ACTIVE인 채로 삭제 표시만 있는 계정 */
    private void deleted(String name, Group g) {
        User u = user(name, g, Status.ACTIVE);
        org.springframework.test.util.ReflectionTestUtils.setField(u, "deletedAt", java.time.LocalDateTime.now());
        userRepository.save(u);
    }

    private Activity act(Group g, LocalDate date, ActivityType type, boolean cancelled) {
        Activity a = Activity.builder().group(g).activityDate(date).activityType(type).createdBy(CreatedBy.AUTO).build();
        a.cancel(cancelled);
        return activityRepository.save(a);
    }

    private Activity regular(Group g, LocalDate date) {
        return act(g, date, ActivityType.REGULAR, false);
    }

    private void respond(User u, Activity a, ParticipationType t) {
        participationRepository.save(Participation.builder().activity(a).user(u).type(t).build());
    }

    private static LocalDate d(int m, int day) {
        return LocalDate.of(2026, m, day);
    }

    // ---------------------------------------------------------------- E-1 조별 충족 현황

    @Test
    @DisplayName("E-1: 보장은 그 달 조의 정규(REGULAR)이고 취소 안 된 활동 수다 (자유활동과 취소는 뺀다)")
    void attendance_guaranteedCountsRegularNotCancelled() {
        regular(mon, d(11, 2));
        regular(mon, d(11, 9));
        act(mon, d(11, 16), ActivityType.FREE, false);
        act(mon, d(11, 23), ActivityType.REGULAR, true);
        regular(mon, d(11, 30));
        regular(wed, d(11, 4)); // 다른 조

        var r = service.getAttendance(mon.getId(), 2026, 11);

        assertThat(r.getGuaranteedCount()).isEqualTo(3); // 11/2, 11/9, 11/30
        assertThat(r.getGroupId()).isEqualTo(mon.getId());
        assertThat(r.getGroupLabel()).isEqualTo("월 1-3시");
        assertThat(r.getYear()).isEqualTo(2026);
        assertThat(r.getMonth()).isEqualTo(11);
    }

    @Test
    @DisplayName("E-1: 충족은 그 달의 REGULAR와 CARRYOVER 응답이다 (OTHER_GROUP, FREE_ATTEND, ABSENT, 취소된 활동은 뺀다)")
    void attendance_fulfilledCountsRegularAndCarryover() {
        var a1 = regular(mon, d(11, 2));
        var a2 = regular(mon, d(11, 9));
        var a3 = regular(mon, d(11, 16));
        var a4 = regular(mon, d(11, 23));
        var cancelled = act(mon, d(11, 30), ActivityType.REGULAR, true);
        var free = act(mon, d(11, 17), ActivityType.FREE, false);
        User u = user("가", mon, Status.ACTIVE);
        respond(u, a1, ParticipationType.REGULAR);
        respond(u, a2, ParticipationType.CARRYOVER);
        respond(u, a3, ParticipationType.ABSENT);
        respond(u, a4, ParticipationType.OTHER_GROUP);
        respond(u, cancelled, ParticipationType.REGULAR);
        respond(u, free, ParticipationType.FREE_ATTEND);

        var m = service.getAttendance(mon.getId(), 2026, 11).getMembers().get(0);

        assertThat(m.getFulfilled()).isEqualTo(2);
        assertThat(m.getGuaranteed()).isEqualTo(4);
        assertThat(m.getShortfall()).isEqualTo(2);
        assertThat(m.getIsShortfall()).isTrue();
    }

    @Test
    @DisplayName("E-1: 다 채우면 미달 0, isShortfall=false, 초과 충족이어도 shortfall은 0 미만이 되지 않는다")
    void attendance_noShortfallWhenFulfilled() {
        var a1 = regular(mon, d(11, 2));
        var a2 = regular(mon, d(11, 9));
        User full = user("충족", mon, Status.ACTIVE);
        respond(full, a1, ParticipationType.REGULAR);
        respond(full, a2, ParticipationType.REGULAR);
        // 보장 2회인데 이월 응답이 더 있는 경우: 11월 활동에 대한 응답 3개
        var extra = regular(mon, d(11, 16));
        User over = user("초과", mon, Status.ACTIVE);
        respond(over, a1, ParticipationType.REGULAR);
        respond(over, a2, ParticipationType.REGULAR);
        respond(over, extra, ParticipationType.REGULAR);

        var r = service.getAttendance(mon.getId(), 2026, 11);

        assertThat(r.getGuaranteedCount()).isEqualTo(3);
        var byName = r.getMembers().stream().collect(java.util.stream.Collectors.toMap(m -> m.getName(), m -> m));
        assertThat(byName.get("충족").getShortfall()).isEqualTo(1);
        assertThat(byName.get("초과").getShortfall()).isZero();
        assertThat(byName.get("초과").getIsShortfall()).isFalse();
    }

    @Test
    @DisplayName("E-1: 달 경계 - 1일과 말일은 그 달, 앞뒤 달은 제외한다")
    void attendance_monthBoundaries() {
        regular(mon, d(10, 31));
        regular(mon, d(11, 1));
        regular(mon, d(11, 30));
        regular(mon, d(12, 1));
        User u = user("가", mon, Status.ACTIVE);

        assertThat(service.getAttendance(mon.getId(), 2026, 11).getGuaranteedCount()).isEqualTo(2);
        assertThat(service.getAttendance(mon.getId(), 2026, 10).getGuaranteedCount()).isEqualTo(1);
        assertThat(service.getAttendance(mon.getId(), 2026, 12).getGuaranteedCount()).isEqualTo(1);
        assertThat(u.getId()).isNotNull();
    }

    @Test
    @DisplayName("E-1: 그 조의 활동 중(ACTIVE)이고 삭제되지 않은 부원만 나온다 (가입 전, 불합격, 다른 조는 없다)")
    void attendance_membersOfGroup() {
        regular(mon, d(11, 2));
        user("활동", mon, Status.ACTIVE);
        user("대기", mon, Status.PENDING);
        user("불합격", mon, Status.REJECTED);
        deleted("삭제", mon);
        user("다른조", wed, Status.ACTIVE);
        user("조없음", null, Status.ACTIVE);

        var names = service.getAttendance(mon.getId(), 2026, 11).getMembers().stream()
                .map(AttendanceResponse.MemberAttendance::getName).toList();

        assertThat(names).containsExactly("활동");
    }

    @Test
    @DisplayName("E-1: 없는 조는 RESOURCE_NOT_FOUND, 잘못된 달(13월)은 DateTimeException")
    void attendance_errors() {
        Throwable notFound = catchThrowable(() -> service.getAttendance(9999L, 2026, 11));
        assertThat(notFound).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) notFound).getCode()).isEqualTo("RESOURCE_NOT_FOUND");

        assertThat(catchThrowable(() -> service.getAttendance(mon.getId(), 2026, 13))).isInstanceOf(DateTimeException.class);
    }

    // ---------------------------------------------------------------- E-2 미달 부원

    @Test
    @DisplayName("E-2: 미달(보장 > 충족)인 부원만, 조 라벨과 숫자와 함께 나온다. 충족한 부원과 조 없는 부원은 없다")
    void shortfall_onlyShortMembers() {
        var m1 = regular(mon, d(11, 2));
        var m2 = regular(mon, d(11, 9));
        var w1 = regular(wed, d(11, 4));
        User short1 = user("미달", mon, Status.ACTIVE);
        User ok = user("충족", mon, Status.ACTIVE);
        User wedShort = user("수미달", wed, Status.ACTIVE);
        User noGroup = user("조없음", null, Status.ACTIVE);
        respond(short1, m1, ParticipationType.REGULAR);
        respond(ok, m1, ParticipationType.REGULAR);
        respond(ok, m2, ParticipationType.CARRYOVER);
        assertThat(noGroup.getId()).isNotNull();
        assertThat(wedShort.getId()).isNotNull();
        assertThat(w1.getId()).isNotNull();

        var result = service.getShortfall(2026, 11);

        assertThat(result).extracting(ShortfallResponse::getName).containsExactlyInAnyOrder("미달", "수미달");
        var s = result.stream().filter(x -> x.getName().equals("미달")).findFirst().orElseThrow();
        assertThat(s.getGroupLabel()).isEqualTo("월 1-3시");
        assertThat(s.getFulfilled()).isEqualTo(1);
        assertThat(s.getGuaranteed()).isEqualTo(2);
        assertThat(s.getShortfall()).isEqualTo(1);
        var w = result.stream().filter(x -> x.getName().equals("수미달")).findFirst().orElseThrow();
        assertThat(w.getGuaranteed()).isEqualTo(1);
        assertThat(w.getShortfall()).isEqualTo(1);
    }

    @Test
    @DisplayName("E-2: 보장이 0인 조(그 달에 활동이 없음)는 아무도 미달이 아니다")
    void shortfall_zeroGuaranteeNoShortfall() {
        user("가", mon, Status.ACTIVE);

        assertThat(service.getShortfall(2026, 11)).isEmpty();
    }

    @Test
    @DisplayName("E-2: 활동 중(ACTIVE)이고 삭제되지 않은 부원만 나온다")
    void shortfall_activeOnly() {
        regular(mon, d(11, 2));
        user("활동", mon, Status.ACTIVE);
        user("대기", mon, Status.PENDING);
        user("불합격", mon, Status.REJECTED);
        deleted("삭제", mon);

        assertThat(service.getShortfall(2026, 11)).extracting(ShortfallResponse::getName).containsExactly("활동");
    }

    @Test
    @DisplayName("E-1, E-2: 부원과 조가 늘어도 쿼리 수가 같다")
    void queryCountConstant() {
        regular(mon, d(11, 2));
        user("첫째", mon, Status.ACTIVE);
        long attendance = queries(() -> service.getAttendance(mon.getId(), 2026, 11));
        long shortfall = queries(() -> service.getShortfall(2026, 11));

        Group tue = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.TUE).timeSlot(TimeSlot.SLOT_13_15).build());
        regular(tue, d(11, 3));
        for (int i = 0; i < 5; i++) {
            user("월" + i, mon, Status.ACTIVE);
            user("화" + i, tue, Status.ACTIVE);
        }

        assertThat(service.getShortfall(2026, 11)).hasSize(11);
        assertThat(queries(() -> service.getAttendance(mon.getId(), 2026, 11))).isEqualTo(attendance);
        assertThat(queries(() -> service.getShortfall(2026, 11))).isEqualTo(shortfall);
    }

    private long queries(Runnable task) {
        em.flush();
        em.clear();
        var stats = em.getEntityManagerFactory().unwrap(org.hibernate.SessionFactory.class).getStatistics();
        stats.setStatisticsEnabled(true);
        stats.clear();
        task.run();
        return stats.getPrepareStatementCount();
    }

    // ---------------------------------------------------------------- E-3 타조참

    @Test
    @DisplayName("E-3: 활동 중인 부원의 그 달 타조참만 나온다 (취소된 활동, 다른 달, 다른 타입, 비활동 부원은 제외)")
    void otherGroup_basics() {
        var inMonth = regular(wed, d(11, 4));
        var inMonth2 = regular(wed, d(11, 11));
        var cancelled = act(wed, d(11, 18), ActivityType.REGULAR, true);
        var otherMonth = regular(wed, d(12, 2));
        User active = user("활동", mon, Status.ACTIVE);
        User pending = user("대기", mon, Status.PENDING);
        User none = user("없음", mon, Status.ACTIVE);
        respond(active, inMonth, ParticipationType.OTHER_GROUP);
        respond(active, inMonth2, ParticipationType.OTHER_GROUP);
        respond(active, cancelled, ParticipationType.OTHER_GROUP);
        respond(active, otherMonth, ParticipationType.OTHER_GROUP);
        respond(pending, inMonth, ParticipationType.OTHER_GROUP);
        respond(none, inMonth, ParticipationType.REGULAR);

        var result = service.getOtherGroup(2026, 11);

        assertThat(result).hasSize(1);
        var r = result.get(0);
        assertThat(r.getName()).isEqualTo("활동");
        assertThat(r.getCount()).isEqualTo(2);
        assertThat(r.getActivities()).extracting(OtherGroupResponse.ActivityInfo::getDate)
                .containsExactlyInAnyOrder(d(11, 4), d(11, 11));
        assertThat(r.getActivities().get(0).getGroupLabel()).isEqualTo("수 3-5시");
    }

    @Test
    @DisplayName("E-3: 타조참이 없으면 빈 목록이다")
    void otherGroup_empty() {
        user("가", mon, Status.ACTIVE);

        assertThat(service.getOtherGroup(2026, 11)).isEmpty();
    }
}
