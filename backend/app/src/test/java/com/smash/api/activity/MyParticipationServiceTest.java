package com.smash.api.activity;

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
import jakarta.persistence.EntityManager;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/** 내 참여 기록 조회: 실제 쿼리(H2)로 서비스까지 확인한다 */
@DataJpaTest(properties = "spring.jpa.properties.hibernate.generate_statistics=true")
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@org.springframework.context.annotation.Import({com.smash.api.guarantee.GuaranteePeriodService.class, com.smash.api.guarantee.GuaranteeCounter.class,
        com.smash.api.semester.SemesterService.class, com.smash.config.ClockConfig.class})
class MyParticipationServiceTest {

    @Autowired UserRepository userRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired ActivityRepository activityRepository;
    @Autowired ParticipationRepository participationRepository;
    @Autowired EntityManager em;
    @Autowired com.smash.api.guarantee.GuaranteePeriodService periodService;
    @Autowired com.smash.api.guarantee.GuaranteeCounter guaranteeCounter;

    MyParticipationService service;
    Group wed13;   // 수 1-3시 (내 조)
    Group fri15;   // 금 3-5시 (다른 조)
    User me;
    User other;

    @BeforeEach
    void setUp() {
        service = new MyParticipationService(userRepository, activityRepository, participationRepository,
                groupRepository, periodService, guaranteeCounter);
        wed13 = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.WED).timeSlot(TimeSlot.SLOT_13_15).build());
        fri15 = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.FRI).timeSlot(TimeSlot.SLOT_15_17).build());
        me = user("20250001", wed13);
        other = user("20250002", wed13);
    }

    private User user(String studentNo, Group group) {
        User u = User.builder().studentNo(studentNo).name("부원" + studentNo).password("x")
                .department("학과").phone("010").role(Role.MEMBER).status(Status.ACTIVE).build();
        if (group != null) u.assignGroup(group.getId());
        return userRepository.save(u);
    }

    private Activity activity(Group g, LocalDate date, ActivityType type, boolean cancelled) {
        Activity a = Activity.builder().group(g).activityDate(date).activityType(type).createdBy(CreatedBy.AUTO).build();
        a.cancel(cancelled);
        return activityRepository.save(a);
    }

    private Activity regular(Group g, LocalDate date) {
        return activity(g, date, ActivityType.REGULAR, false);
    }

    private Participation respond(User u, Activity a, ParticipationType t, Activity target) {
        return participationRepository.save(Participation.builder().activity(a).user(u).type(t).carryoverTarget(target).build());
    }

    private MyParticipationResponse get(User u, String from, String to) {
        em.flush();
        em.clear();
        return service.getMyParticipations(u.getId(), from, to);
    }

    private static LocalDate d(int y, int m, int day) {
        return LocalDate.of(y, m, day);
    }

    private static void assertInvalid(Throwable t) {
        assertThat(t).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) t).getCode()).isEqualTo("INVALID_INPUT");
    }

    @Test
    @DisplayName("기간 안의 기록만, 날짜순으로 돌려준다 (경계 날짜 포함, 밖은 제외)")
    void periodInclusiveAndOrdered() {
        Activity before = regular(wed13, d(2026, 11, 4));
        Activity first = regular(wed13, d(2026, 11, 11));
        Activity last = regular(wed13, d(2026, 11, 25));
        Activity after = regular(wed13, d(2026, 12, 2));
        for (Activity a : List.of(last, after, first, before)) respond(me, a, ParticipationType.REGULAR, null);

        MyParticipationResponse r = get(me, "2026-11-11", "2026-11-25");

        assertThat(r.getItems()).extracting(MyParticipationResponse.Item::getActivityId)
                .containsExactly(first.getId(), last.getId());
        assertThat(r.getFrom()).isEqualTo(d(2026, 11, 11));
        assertThat(r.getTo()).isEqualTo(d(2026, 11, 25));
    }

    @Test
    @DisplayName("항목에 활동, 조 이름, 시간대, 참여 종류가 담긴다")
    void itemFields() {
        Activity a = regular(wed13, d(2026, 11, 11));
        respond(me, a, ParticipationType.REGULAR, null);

        MyParticipationResponse.Item item = get(me, "2026-11-01", "2026-11-30").getItems().get(0);

        assertThat(item.getActivityId()).isEqualTo(a.getId());
        assertThat(item.getActivityDate()).isEqualTo(d(2026, 11, 11));
        assertThat(item.getGroupId()).isEqualTo(wed13.getId());
        assertThat(item.getGroupLabel()).isEqualTo("수 1-3시");
        assertThat(item.getTimeSlot()).isEqualTo("SLOT_13_15");
        assertThat(item.getTimeSlotLabel()).isEqualTo("1-3시");
        assertThat(item.getType()).isEqualTo("REGULAR");
        assertThat(item.getCarryoverTargetActivityId()).isNull();
        assertThat(item.getCarryoverTargetDate()).isNull();
        assertThat(item.isFree()).isFalse();
    }

    @Test
    @DisplayName("같은 날 다른 조 활동에 한 응답도 각각 나온다 (조 이름으로 구분)")
    void sameDayDifferentGroups() {
        LocalDate day = d(2026, 11, 13);
        Activity mine = regular(wed13, day);
        Activity theirs = regular(fri15, day);
        respond(me, mine, ParticipationType.REGULAR, null);
        respond(me, theirs, ParticipationType.OTHER_GROUP, null);

        List<MyParticipationResponse.Item> items = get(me, "2026-11-13", "2026-11-13").getItems();

        assertThat(items).hasSize(2);
        assertThat(items).extracting(MyParticipationResponse.Item::getGroupLabel)
                .containsExactlyInAnyOrder("수 1-3시", "금 3-5시");
        assertThat(items).extracting(MyParticipationResponse.Item::getType)
                .containsExactlyInAnyOrder("REGULAR", "OTHER_GROUP");
    }

    @Test
    @DisplayName("이월: 대상 활동의 id와 날짜가 같이 나온다")
    void carryoverWithTarget() {
        Activity attended = regular(wed13, d(2026, 11, 18));
        Activity skipped = regular(wed13, d(2026, 11, 11));
        respond(me, attended, ParticipationType.CARRYOVER, skipped);

        MyParticipationResponse.Item item = get(me, "2026-11-01", "2026-11-30").getItems().get(0);

        assertThat(item.getType()).isEqualTo("CARRYOVER");
        assertThat(item.getActivityDate()).isEqualTo(d(2026, 11, 18));
        assertThat(item.getCarryoverTargetActivityId()).isEqualTo(skipped.getId());
        assertThat(item.getCarryoverTargetDate()).isEqualTo(d(2026, 11, 11));
    }

    @Test
    @DisplayName("타조참과 불참도 기록에 나오지만 참여 횟수에는 세지 않는다")
    void otherGroupAndAbsentListedNotCounted() {
        respond(me, regular(fri15, d(2026, 11, 6)), ParticipationType.OTHER_GROUP, null);
        respond(me, regular(wed13, d(2026, 11, 11)), ParticipationType.ABSENT, null);

        MyParticipationResponse r = get(me, "2026-11-01", "2026-11-30");

        assertThat(r.getItems()).extracting(MyParticipationResponse.Item::getType)
                .containsExactlyInAnyOrder("OTHER_GROUP", "ABSENT");
        assertThat(r.getMonths().get(0).getParticipatedCount()).isZero();
    }

    @Test
    @DisplayName("자유활동: 자유활동 표시가 켜지고 참여 횟수와 보장 횟수에서 빠진다")
    void freeActivityExcludedFromCounts() {
        regular(wed13, d(2026, 11, 4));
        Activity free = activity(wed13, d(2026, 11, 11), ActivityType.FREE, false);
        respond(me, free, ParticipationType.FREE_ATTEND, null);

        MyParticipationResponse r = get(me, "2026-11-01", "2026-11-30");

        assertThat(r.getItems()).hasSize(1);
        assertThat(r.getItems().get(0).isFree()).isTrue();
        assertThat(r.getItems().get(0).getType()).isEqualTo("FREE_ATTEND");
        assertThat(r.getMonths().get(0).getParticipatedCount()).isZero();
        assertThat(r.getMonths().get(0).getGuaranteedCount()).isEqualTo(1);
    }

    @Test
    @DisplayName("참여 횟수는 정규 참여와 이월이고, 보장 횟수는 내 조의 그 달 정규 활동 수이다")
    void monthSummaryCounts() {
        Activity a1 = regular(wed13, d(2026, 11, 4));
        Activity a2 = regular(wed13, d(2026, 11, 11));
        Activity a3 = regular(wed13, d(2026, 11, 18));
        Activity a4 = regular(wed13, d(2026, 11, 25));
        respond(me, a1, ParticipationType.REGULAR, null);
        respond(me, a2, ParticipationType.REGULAR, null);
        respond(me, a4, ParticipationType.CARRYOVER, a3);
        regular(fri15, d(2026, 11, 6)); // 다른 조 활동은 보장 횟수에 안 든다

        MyParticipationResponse.MonthSummary m = get(me, "2026-11-01", "2026-11-30").getMonths().get(0);

        assertThat(m.getYear()).isEqualTo(2026);
        assertThat(m.getMonth()).isEqualTo(11);
        assertThat(m.getGuaranteedCount()).isEqualTo(4);
        assertThat(m.getParticipatedCount()).isEqualTo(3);
    }

    @Test
    @DisplayName("취소된 활동의 기록은 목록과 횟수에서 뺀다 (보장 횟수도 취소를 뺀다)")
    void cancelledActivityIgnored() {
        Activity ok = regular(wed13, d(2026, 11, 4));
        Activity cancelled = activity(wed13, d(2026, 11, 11), ActivityType.REGULAR, true);
        respond(me, ok, ParticipationType.REGULAR, null);
        respond(me, cancelled, ParticipationType.REGULAR, null);

        MyParticipationResponse r = get(me, "2026-11-01", "2026-11-30");

        assertThat(r.getItems()).extracting(MyParticipationResponse.Item::getActivityId).containsExactly(ok.getId());
        assertThat(r.getMonths().get(0).getParticipatedCount()).isEqualTo(1);
        assertThat(r.getMonths().get(0).getGuaranteedCount()).isEqualTo(1);
    }

    @Test
    @DisplayName("기록이 없으면 빈 목록과 참여 0이다 (보장 횟수는 그대로)")
    void noRecords() {
        regular(wed13, d(2026, 11, 4));
        regular(wed13, d(2026, 11, 11));

        MyParticipationResponse r = get(me, "2026-11-01", "2026-11-30");

        assertThat(r.getItems()).isEmpty();
        assertThat(r.getMonths()).hasSize(1);
        assertThat(r.getMonths().get(0).getParticipatedCount()).isZero();
        assertThat(r.getMonths().get(0).getGuaranteedCount()).isEqualTo(2);
    }

    @Test
    @DisplayName("조가 없는 부원은 빈 목록과 보장 0, 참여 0이다")
    void noGroup() {
        regular(wed13, d(2026, 11, 4));
        User loner = user("20250003", null);

        MyParticipationResponse r = get(loner, "2026-11-01", "2026-11-30");

        assertThat(r.getItems()).isEmpty();
        assertThat(r.getMonths().get(0).getGuaranteedCount()).isZero();
        assertThat(r.getMonths().get(0).getParticipatedCount()).isZero();
    }

    @Test
    @DisplayName("다른 부원의 기록은 섞이지 않는다 (목록과 횟수 모두)")
    void otherUsersNotMixed() {
        Activity a = regular(wed13, d(2026, 11, 4));
        Activity b = regular(wed13, d(2026, 11, 11));
        respond(me, a, ParticipationType.REGULAR, null);
        respond(other, a, ParticipationType.REGULAR, null);
        respond(other, b, ParticipationType.REGULAR, null);

        MyParticipationResponse mine = get(me, "2026-11-01", "2026-11-30");
        MyParticipationResponse theirs = get(other, "2026-11-01", "2026-11-30");

        assertThat(mine.getItems()).hasSize(1);
        assertThat(mine.getMonths().get(0).getParticipatedCount()).isEqualTo(1);
        assertThat(theirs.getItems()).hasSize(2);
        assertThat(theirs.getMonths().get(0).getParticipatedCount()).isEqualTo(2);
    }

    @Test
    @DisplayName("달을 걸치는 기간: 항목은 기간 안만, 요약은 걸친 달마다 그 달 전체를 센다")
    void periodAcrossMonths() {
        Activity nov25 = regular(wed13, d(2026, 11, 25));
        Activity nov18 = regular(wed13, d(2026, 11, 18)); // 기간 밖이지만 11월 요약에는 든다
        Activity dec2 = regular(wed13, d(2026, 12, 2));
        Activity dec9 = regular(wed13, d(2026, 12, 9));   // 기간 밖
        respond(me, nov18, ParticipationType.REGULAR, null);
        respond(me, nov25, ParticipationType.REGULAR, null);
        respond(me, dec2, ParticipationType.REGULAR, null);
        respond(me, dec9, ParticipationType.REGULAR, null);

        MyParticipationResponse r = get(me, "2026-11-23", "2026-12-05");

        assertThat(r.getItems()).extracting(MyParticipationResponse.Item::getActivityId)
                .containsExactly(nov25.getId(), dec2.getId());
        assertThat(r.getMonths()).hasSize(2);
        assertThat(r.getMonths().get(0).getMonth()).isEqualTo(11);
        assertThat(r.getMonths().get(0).getParticipatedCount()).isEqualTo(2);
        assertThat(r.getMonths().get(0).getGuaranteedCount()).isEqualTo(2);
        assertThat(r.getMonths().get(1).getYear()).isEqualTo(2026);
        assertThat(r.getMonths().get(1).getMonth()).isEqualTo(12);
        assertThat(r.getMonths().get(1).getParticipatedCount()).isEqualTo(2);
        assertThat(r.getMonths().get(1).getGuaranteedCount()).isEqualTo(2);
    }

    @Test
    @DisplayName("해를 넘기는 기간도 달 순서대로 나온다")
    void periodAcrossYears() {
        MyParticipationResponse r = get(me, "2026-12-20", "2027-01-10");

        assertThat(r.getMonths()).extracting(MyParticipationResponse.MonthSummary::getYear).containsExactly(2026, 2027);
        assertThat(r.getMonths()).extracting(MyParticipationResponse.MonthSummary::getMonth).containsExactly(12, 1);
    }

    @Test
    @DisplayName("기간이 하루(from == to)여도 된다")
    void singleDay() {
        Activity a = regular(wed13, d(2026, 11, 11));
        respond(me, a, ParticipationType.REGULAR, null);

        assertThat(get(me, "2026-11-11", "2026-11-11").getItems()).hasSize(1);
    }

    @ParameterizedTest
    @ValueSource(strings = {"2026-13-01", "2026-11-31", "20261101", "2026/11/01", "abc", "", "  "})
    @DisplayName("날짜 형식이 틀리거나 비면 INVALID_INPUT")
    void invalidFormat(String bad) {
        assertInvalid(catchThrowable(() -> service.getMyParticipations(me.getId(), bad, "2026-11-30")));
        assertInvalid(catchThrowable(() -> service.getMyParticipations(me.getId(), "2026-11-01", bad)));
    }

    @Test
    @DisplayName("from이나 to가 없으면 INVALID_INPUT")
    void missingParams() {
        assertInvalid(catchThrowable(() -> service.getMyParticipations(me.getId(), null, "2026-11-30")));
        assertInvalid(catchThrowable(() -> service.getMyParticipations(me.getId(), "2026-11-01", null)));
    }

    @Test
    @DisplayName("from이 to보다 늦으면 INVALID_INPUT")
    void reversed() {
        assertInvalid(catchThrowable(() -> service.getMyParticipations(me.getId(), "2026-11-30", "2026-11-01")));
    }

    @Test
    @DisplayName("기간은 최대 62일: 62일은 되고 63일은 INVALID_INPUT")
    void tooLong() {
        // 2026-11-01 ~ 2026-12-31 = 61일, 2026-11-01 ~ 2027-01-01 = 62일, ~ 2027-01-02 = 63일
        assertThat(get(me, "2026-11-01", "2027-01-01").getMonths()).hasSize(3);
        assertInvalid(catchThrowable(() -> service.getMyParticipations(me.getId(), "2026-11-01", "2027-01-02")));
        assertInvalid(catchThrowable(() -> service.getMyParticipations(me.getId(), "2000-01-01", "2100-01-01")));
    }

    @Test
    @DisplayName("없는 사용자는 RESOURCE_NOT_FOUND")
    void unknownUser() {
        Throwable t = catchThrowable(() -> service.getMyParticipations(999_999L, "2026-11-01", "2026-11-30"));
        assertThat(t).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) t).getCode()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("쿼리 수는 기록 개수와 상관없이 같다 (N+1 없음)")
    void queryCountIndependentOfRecordCount() {
        SessionFactory sf = em.getEntityManagerFactory().unwrap(SessionFactory.class);
        Statistics stats = sf.getStatistics();

        Activity first = regular(wed13, d(2026, 11, 4));
        respond(me, first, ParticipationType.REGULAR, null);
        em.flush();
        em.clear();
        stats.clear();
        service.getMyParticipations(me.getId(), "2026-11-01", "2026-11-30");
        long one = stats.getPrepareStatementCount();

        // 이월 대상은 기록 목록에 없는 활동이어야 한다 (목록에 있으면 이미 불러온 것이라 지연 조회가 안 보인다)
        Group mon13 = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_13_15).build());
        for (int day = 5; day <= 28; day++) {
            Activity a = (day % 2 == 0) ? regular(fri15, d(2026, 11, day)) : regular(wed13, d(2026, 11, day));
            Activity target = day % 3 == 0 ? regular(mon13, d(2026, 11, day)) : null;
            respond(me, a, target != null ? ParticipationType.CARRYOVER : ParticipationType.REGULAR, target);
        }
        em.flush();
        em.clear();
        stats.clear();
        MyParticipationResponse r = service.getMyParticipations(me.getId(), "2026-11-01", "2026-11-30");
        long many = stats.getPrepareStatementCount();

        assertThat(r.getItems()).hasSize(25);
        assertThat(many).isEqualTo(one);
        // 사용자 1 + 기록 1 + (한 달) 보장 수 1 + 참여 수 1 + 보장 기간 6
        assertThat(many).isEqualTo(10);
    }

    @Test
    @DisplayName("두 달에 걸쳐도 쿼리는 13번이다 (사용자 1 + 기록 1 + 달마다 2 + 보장 기간 6)")
    void queryCountTwoMonths() {
        SessionFactory sf = em.getEntityManagerFactory().unwrap(SessionFactory.class);
        respond(me, regular(wed13, d(2026, 11, 25)), ParticipationType.REGULAR, null);
        em.flush();
        em.clear();
        sf.getStatistics().clear();

        service.getMyParticipations(me.getId(), "2026-11-20", "2026-12-10");

        assertThat(sf.getStatistics().getPrepareStatementCount()).isEqualTo(12);
    }
}
