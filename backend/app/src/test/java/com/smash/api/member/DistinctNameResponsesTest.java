package com.smash.api.member;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import com.smash.api.activity.ActivityDayPlanner;
import com.smash.api.activity.ActivityPhotoService;
import com.smash.api.activity.ActivityService;
import com.smash.api.admin.AdminMemberService;
import com.smash.api.application.ApplicationService;
import com.smash.api.assignment.AssignmentService;
import com.smash.api.attendent.AttendanceService;
import com.smash.auth.LoginAttemptService;
import com.smash.api.auth.WithdrawalService;
import com.smash.api.dues.DuesService;
import com.smash.api.duesround.DuesPaymentService;
import com.smash.api.duesround.DuesRoundService;
import com.smash.api.duesround.DuesTargetService;
import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushDispatcher;
import com.smash.api.guarantee.GuaranteeCounter;
import com.smash.api.guarantee.GuaranteePeriodService;
import com.smash.api.poll.PollService;
import com.smash.api.schedule.CalendarEventService;
import com.smash.api.semester.SemesterService;
import com.smash.api.transport.TaxiSettlementService;
import com.smash.api.transport.TransportPushService;
import com.smash.api.transport.TransportService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.config.ClockConfig;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityPhoto;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.activity.CreatedBy;
import com.smash.domain.application.Application;
import com.smash.domain.application.ApplicationForm;
import com.smash.domain.application.ApplicationMemo;
import com.smash.domain.duesround.DuesRound;
import com.smash.domain.duesround.DuesRoundAmount;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.poll.Poll;
import com.smash.domain.poll.PollOption;
import com.smash.domain.poll.PollVote;
import com.smash.domain.schedule.Schedule;
import com.smash.domain.transport.TaxiSettlement;
import com.smash.domain.transport.TaxiSettlementPayment;
import com.smash.domain.transport.TransportGroup;
import com.smash.domain.transport.TransportMember;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.scheduler.ActivityScheduler;
import jakarta.persistence.EntityManager;
import jakarta.persistence.EntityManagerFactory;
import org.hibernate.SessionFactory;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Supplier;

import static org.assertj.core.api.Assertions.assertThat;

/** 사람 이름을 주는 모든 응답에 구분 이름이 있고, 필요할 때만 값이 있으며, 부원 수만큼 조회가 늘지 않는다 (진짜 DB) */
@DataJpaTest(properties = "spring.jpa.properties.hibernate.generate_statistics=true")
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({PollService.class, ActivityService.class, ActivityPhotoService.class, TransportService.class,
        TransportPushService.class, TaxiSettlementService.class, PushDispatcher.class, AttendanceService.class,
        GuaranteePeriodService.class, GuaranteeCounter.class, SemesterService.class, DuesService.class,
        DuesRoundService.class, DuesTargetService.class, DuesPaymentService.class, ActivityDayPlanner.class,
        AssignmentService.class, CalendarEventService.class, ApplicationService.class, AdminMemberService.class,
        WithdrawalService.class, LoginAttemptService.class, ClockConfig.class})
class DistinctNameResponsesTest {

    private static final String TAG = "1학년";
    private static final LocalDate DATE = LocalDate.of(2026, 12, 7); // 월

    @Autowired PollService pollService;
    @Autowired ActivityService activityService;
    @Autowired ActivityPhotoService photoService;
    @Autowired TransportService transportService;
    @Autowired TaxiSettlementService settlementService;
    @Autowired AttendanceService attendanceService;
    @Autowired DuesService duesService;
    @Autowired DuesRoundService roundService;
    @Autowired AssignmentService assignmentService;
    @Autowired CalendarEventService calendarService;
    @Autowired ApplicationService applicationService;
    @Autowired AdminMemberService memberService;
    @Autowired EntityManager em;
    @Autowired EntityManagerFactory emf;
    @MockitoBean FcmService fcmService;
    @MockitoBean ActivityScheduler scheduler;
    @MockitoBean PasswordEncoder encoder;

    private final ObjectMapper json = new ObjectMapper().registerModule(new JavaTimeModule());
    private int seq;
    private Group mon;
    private Group wed;
    private User me;      // 구분 이름이 정해진 김민수. 결제자, 작성자이기도 하다
    private User twin;    // 이름이 같은 다른 부원 (구분 이름 없음)
    private User noGroup; // 조가 없는 박서연 (구분 이름 있음)
    private User noGroupTwin;
    private Activity monday;
    private Activity wednesday;
    private Poll poll;
    private PollOption option;
    private TransportGroup car;
    private TaxiSettlement settlement;
    private Application application;
    private DuesRound round;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    private <T> T save(T entity) {
        em.persist(entity);
        return entity;
    }

    private User user(String name, Group group, String tag) {
        User u = User.builder().studentNo("2026" + (1000 + ++seq)).name(name).password("x").department("학과")
                .phone("010").role(Role.MEMBER).status(Status.ACTIVE).build();
        u.assignGroup(group == null ? null : group.getId());
        u.changeDistinctName(tag);
        return save(u);
    }

    @BeforeEach
    void data() {
        mon = save(Group.builder().dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_13_15).build());
        wed = save(Group.builder().dayOfWeek(DayOfWeek.WED).timeSlot(TimeSlot.SLOT_13_15).build());
        me = user("김민수", mon, TAG);
        twin = user("김민수", mon, null);
        noGroup = user("박서연", null, TAG);
        noGroupTwin = user("박서연", null, null);
        monday = activity(mon, DATE);
        activity(mon, DATE.plusDays(7));
        wednesday = activity(wed, DATE.plusDays(2));
        save(Participation.builder().activity(wednesday).user(me).type(ParticipationType.OTHER_GROUP).build());
        poll = save(Poll.builder().title("투표").createdBy(me).build());
        option = save(PollOption.builder().poll(poll).content("가").orderIndex(0).build());
        car = save(TransportGroup.builder().activity(monday).groupNumber(1).build());
        settlement = save(TaxiSettlement.builder().transportGroup(car).activity(monday).payer(me).totalAmount(100)
                .amountPerPerson(50).accountBank("은행").accountNumber("1").build());
        save(ActivityPhoto.builder().activity(monday).uploadedBy(me).filePath("/a/b.jpg").build());
        save(Schedule.builder().title("회의").date(DATE).createdBy(me).build());
        ApplicationForm form = save(ApplicationForm.builder().isActive(true)
                .startDate(DATE.atStartOfDay()).endDate(DATE.plusDays(1).atStartOfDay()).build());
        application = save(Application.builder().form(form).name("지원자").studentNo("20269999").department("학과")
                .phone("010").availabilities("").build());
        save(ApplicationMemo.builder().application(application).admin(me).content("메모").build());
        round = save(DuesRound.builder().name("12월").startDate(DATE).endDate(DATE.plusDays(11))
                .dueDate(DATE).baseFee(5000).perSessionFee(2000).build());
        save(DuesRoundAmount.builder().roundId(round.getId()).dayOfWeek(DayOfWeek.MON).sessionCount(2).amount(9000).build());
        join(me);
        join(twin);
    }

    private Activity activity(Group group, LocalDate date) {
        return save(Activity.builder().group(group).activityDate(date).activityType(ActivityType.REGULAR)
                .createdBy(CreatedBy.AUTO).build());
    }

    /** 참여, 투표, 탑승, 정산에 모두 넣는다 */
    private void join(User u) {
        save(Participation.builder().activity(monday).user(u).type(ParticipationType.REGULAR).build());
        save(PollVote.builder().poll(poll).option(option).user(u).build());
        save(TransportMember.builder().transportGroup(car).user(u).build());
        save(TaxiSettlementPayment.builder().settlement(settlement).user(u).build());
    }

    private Map<String, Supplier<Object>> responses() {
        String date = DATE.toString();
        Map<String, Supplier<Object>> r = new LinkedHashMap<>();
        r.put("투표 상세", () -> pollService.getDetail(me.getId(), poll.getId()));
        r.put("투표 목록", () -> pollService.getList(me.getId(), null));
        r.put("활동 상세", () -> activityService.getActivityDetail(me.getId(), monday.getId()));
        r.put("참여자 목록", () -> activityService.getParticipants(monday.getId()));
        r.put("활동 사진", () -> photoService.getPhotos(monday.getId()));
        r.put("호차", () -> transportService.getGroups(monday.getId()));
        r.put("정산", () -> settlementService.getSettlement(monday.getId(), car.getId(), me.getId()));
        r.put("조별 출석 월", () -> attendanceService.getAttendance(mon.getId(), 2026, 12));
        r.put("조별 출석 날짜", () -> attendanceService.getAttendanceByDate(mon.getId(), date));
        r.put("미달 월", () -> attendanceService.getShortfall(2026, 12));
        r.put("미달 날짜", () -> attendanceService.getShortfallByDate(date));
        r.put("타조참 월", () -> attendanceService.getOtherGroup(2026, 12));
        r.put("타조참 날짜", () -> attendanceService.getOtherGroupByDate(date));
        r.put("옛 회비 목록", duesService::getAll);
        r.put("회차 상세", () -> roundService.detail(round.getId()));
        r.put("부원 목록", memberService::getAllMembers);
        r.put("조 부원 목록", () -> memberService.getGroupMembers(mon.getId()));
        r.put("부원 상세", () -> memberService.getMember(me.getId(), me.getId()));
        r.put("미배정 목록", assignmentService::getUnassignedMembers);
        r.put("배정 미리보기", assignmentService::preview);
        r.put("가능 시간 미제출", assignmentService::getAvailabilityStatus);
        r.put("일정", () -> calendarService.getEvents(2026, 12));
        r.put("지원서 메모", () -> applicationService.getApplication(application.getId()));
        return r;
    }

    /** 구분 이름을 보여 주는 필드의 값들 (저장된 값 필드는 뺀다) */
    private List<String> shown(Supplier<Object> response) {
        em.flush();
        em.clear();
        List<String> values = new ArrayList<>();
        collect(json.valueToTree(response.get()), values);
        return values;
    }

    private static void collect(JsonNode node, List<String> out) {
        node.fields().forEachRemaining(f -> {
            String key = f.getKey();
            if (key.toLowerCase().endsWith("distinctname") && !key.equals("savedDistinctName")) {
                out.add(f.getValue().isNull() ? "null" : f.getValue().asText());
            }
        });
        node.forEach(child -> collect(child, out));
    }

    @Test
    @DisplayName("이름이 겹치면: 이름을 주는 모든 응답에서 구분 이름이 나온다. 정하지 않은 동명이인은 null이다")
    void shownWhenNamesOverlap() {
        responses().forEach((name, response) -> assertThat(shown(response)).as(name).contains(TAG));
        assertThat(shown(responses().get("참여자 목록"))).containsExactlyInAnyOrder(TAG, "null");
    }

    @Test
    @DisplayName("이름이 겹치지 않으면: 구분 이름이 저장되어 있어도 모든 응답에서 null이다 (필드는 있다)")
    void hiddenWhenUnique() {
        // 동명이인이 활동 중이 아니게 되면 겹치지 않는다
        em.createQuery("UPDATE User u SET u.status = 'PENDING' WHERE u.id IN :ids")
                .setParameter("ids", List.of(twin.getId(), noGroupTwin.getId())).executeUpdate();
        responses().forEach((name, response) ->
                assertThat(shown(response)).as(name).isNotEmpty().containsOnly("null"));
    }

    @Test
    @DisplayName("임원의 부원 목록과 상세: 저장된 구분 이름과 같은 이름이 있는지를 따로 준다")
    void adminFields() {
        em.flush();
        var mine = memberService.getAllMembers().stream().filter(m -> m.getId().equals(me.getId())).findFirst().orElseThrow();
        assertThat(mine.getSavedDistinctName()).isEqualTo(TAG);
        assertThat(mine.isHasSameName()).isTrue();
        em.createQuery("UPDATE User u SET u.deletedAt = CURRENT_TIMESTAMP WHERE u.id = :id")
                .setParameter("id", twin.getId()).executeUpdate();
        em.clear();
        JsonNode detail = json.valueToTree(memberService.getMember(me.getId(), me.getId()));
        assertThat(detail.get("savedDistinctName").asText()).isEqualTo(TAG);
        assertThat(detail.get("hasSameName").asBoolean()).isFalse();
        assertThat(detail.get("distinctName").isNull()).isTrue();
    }

    @Test
    @DisplayName("투표: 기존 voters는 이름 문자열 그대로이고 voterDetails가 같은 순서다. 익명이면 둘 다 비어 있다")
    void pollVoters() {
        em.flush();
        var result = pollService.getDetail(me.getId(), poll.getId()).getOptions().getFirst();
        assertThat(result.getVoters()).containsExactly("김민수", "김민수");
        assertThat(result.getVoterDetails()).extracting("name").isEqualTo(result.getVoters());

        Poll secret = save(Poll.builder().title("익명").isAnonymous(true).createdBy(me).build());
        PollOption o = save(PollOption.builder().poll(secret).content("가").orderIndex(0).build());
        save(PollVote.builder().poll(secret).option(o).user(me).build());
        em.flush();
        var anonymous = pollService.getDetail(me.getId(), secret.getId()).getOptions().getFirst();
        assertThat(anonymous.getVoteCount()).isEqualTo(1);
        assertThat(anonymous.getVoters()).isEmpty();
        assertThat(anonymous.getVoterDetails()).isEmpty();
    }

    @Test
    @DisplayName("투표: voterDetails의 isMe는 이름이 같아도 본인에게만 true다. 익명이면 본인 표시도 없다")
    void pollVoterIsMe() {
        em.flush();
        JsonNode mine = json.valueToTree(pollService.getDetail(me.getId(), poll.getId()));
        JsonNode others = json.valueToTree(pollService.getDetail(twin.getId(), poll.getId()));
        assertThat(isMe(mine)).containsExactlyInAnyOrder(true, false);
        assertThat(isMe(others)).containsExactlyElementsOf(isMe(mine).stream().map(b -> !b).toList());
        assertThat(mine.get("options").get(0).get("voterDetails").get(0).fieldNames()).toIterable()
                .containsExactlyInAnyOrder("name", "distinctName", "isMe");
        JsonNode listed = json.valueToTree(pollService.getList(me.getId(), null).stream()
                .filter(p -> p.getId().equals(poll.getId())).findFirst().orElseThrow());
        assertThat(isMe(listed)).isEqualTo(isMe(mine));

        Poll secret = save(Poll.builder().title("익명").isAnonymous(true).createdBy(me).build());
        PollOption o = save(PollOption.builder().poll(secret).content("가").orderIndex(0).build());
        save(PollVote.builder().poll(secret).option(o).user(me).build());
        em.flush();
        assertThat(json.valueToTree(pollService.getDetail(me.getId(), secret.getId())).toString())
                .contains("\"voters\":[]", "\"voterDetails\":[]").doesNotContain("isMe", "김민수");
    }

    private static List<Boolean> isMe(JsonNode poll) {
        List<Boolean> result = new java.util.ArrayList<>();
        poll.get("options").get(0).get("voterDetails").forEach(v -> {
            assertThat(v.has("isMe")).isTrue();
            result.add(v.get("isMe").asBoolean());
        });
        return result;
    }

    @Test
    @DisplayName("쿼리 수: 부원이 20명 늘어도 구분 이름을 위해 늘어나는 조회가 없다")
    void queryCounts() {
        Map<String, Long> before = counts();
        for (int i = 0; i < 20; i++) {
            join(user("부원" + i, mon, null));
        }
        Map<String, Long> after = counts();
        // 이번 변경 전부터 부원마다 조회하던 두 곳 (옛 회비의 납부 여부, 월별 타조참)은 뺀다
        List.of("옛 회비 목록", "타조참 월").forEach(name -> {
            assertThat(after.get(name)).as(name).isEqualTo(before.get(name) + 20);
            before.remove(name);
            after.remove(name);
        });
        assertThat(after).isEqualTo(before);
    }

    private Map<String, Long> counts() {
        Map<String, Long> result = new LinkedHashMap<>();
        var stats = emf.unwrap(SessionFactory.class).getStatistics();
        responses().forEach((name, response) -> {
            em.flush();
            em.clear();
            stats.clear();
            response.get();
            result.put(name, stats.getPrepareStatementCount());
        });
        return result;
    }
}
