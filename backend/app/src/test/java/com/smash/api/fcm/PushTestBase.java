package com.smash.api.fcm;

import com.google.firebase.FirebaseOptions;
import com.smash.api.poll.PollRequest;
import com.smash.api.poll.PollService;
import com.smash.api.transport.TaxiSettlementRequest;
import com.smash.api.transport.TaxiSettlementService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.domain.activity.*;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.poll.PollOptionRepository;
import com.smash.domain.poll.PollRepository;
import com.smash.domain.poll.PollVoteRepository;
import com.smash.domain.transport.*;
import com.smash.domain.user.*;
import com.smash.scheduler.ActivityScheduler;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.springframework.aop.framework.ProxyFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.AnnotationTransactionAttributeSource;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.interceptor.TransactionInterceptor;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.LocalDate;
import java.time.LocalTime;
import java.util.Base64;
import java.util.List;

/**
 * 정산, 투표, 활동 마감 알림의 통합 시험 준비: 진짜 DB(H2), 진짜 FcmService, 진짜 Firebase SDK에 네트워크만 가짜.
 * 테스트를 감싸는 트랜잭션이 없어 커밋과 롤백이 실제로 일어난다. 그래서 끝날 때마다 모든 테이블을 비운다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Transactional(propagation = Propagation.NOT_SUPPORTED)
abstract class PushTestBase {

    /** 투표 마감 전이도록 언제 돌려도 미래인 날 */
    static final LocalDate DAY = LocalDate.now().plusDays(7);

    @Autowired TaxiSettlementRepository settlementRepository;
    @Autowired TaxiSettlementPaymentRepository settlementPaymentRepository;
    @Autowired TransportGroupRepository transportGroupRepository;
    @Autowired TransportMemberRepository transportMemberRepository;
    @Autowired ActivityRepository activityRepository;
    @Autowired ActivityScheduleRepository scheduleRepository;
    @Autowired FreePeriodRepository freePeriodRepository;
    @Autowired ParticipationRepository participationRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired UserRepository userRepository;
    @Autowired FcmTokenRepository tokenRepository;
    @Autowired UserNotificationSettingRepository settingRepository;
    @Autowired PollRepository pollRepository;
    @Autowired PollOptionRepository optionRepository;
    @Autowired PollVoteRepository voteRepository;
    @Autowired PlatformTransactionManager txManager;

    final FakeFirebase firebase = new FakeFirebase();
    FcmService fcmService;
    PushDispatcher dispatcher;
    TaxiSettlementService settlementService;
    PollService pollService;
    ActivityScheduler scheduler;
    private int seq = 0;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @BeforeEach
    void wire() {
        firebase.start(FirebaseOptions.builder().setCredentials(FakeFirebase.CREDENTIALS));
        fcmService = new FcmService(tokenRepository, userRepository, settingRepository);
        dispatcher = new PushDispatcher(txManager);
        wireServices();
    }

    void wireServices() {
        settlementService = tx(new TaxiSettlementService(settlementRepository, settlementPaymentRepository,
                transportGroupRepository, transportMemberRepository, activityRepository, userRepository, fcmService,
                dispatcher));
        pollService = tx(new PollService(pollRepository, optionRepository, voteRepository, userRepository, fcmService,
                dispatcher));
        scheduler = new ActivityScheduler(scheduleRepository, activityRepository, groupRepository,
                freePeriodRepository, userRepository, fcmService, participationRepository, null);
    }

    /** 맡긴 발송이 모두 끝날 때까지 기다린다 */
    void finishSending() {
        dispatcher.shutdown();
    }

    @SuppressWarnings("unchecked")
    private <T> T tx(T target) {
        ProxyFactory factory = new ProxyFactory(target);
        factory.setProxyTargetClass(true);
        factory.addAdvice(new TransactionInterceptor(txManager, new AnnotationTransactionAttributeSource()));
        return (T) factory.getProxy();
    }

    @AfterEach
    void cleanAll() {
        dispatcher.shutdown();
        FakeFirebase.stop();
        voteRepository.deleteAll();
        optionRepository.deleteAll();
        pollRepository.deleteAll();
        settlementPaymentRepository.deleteAll();
        settlementRepository.deleteAll();
        transportMemberRepository.deleteAll();
        transportGroupRepository.deleteAll();
        participationRepository.deleteAll();
        activityRepository.deleteAll();
        tokenRepository.deleteAll();
        settingRepository.deleteAll();
        userRepository.deleteAll();
        groupRepository.deleteAll();
    }

    // ---------------------------------------------------------------- 준비 도우미

    /** 기기가 등록되고 알림 설정이 모두 켜진 활동 중 부원. 기기 토큰은 "이름-tok" */
    User member(String name) {
        User u = user(name, Role.MEMBER, Status.ACTIVE);
        settings(u, true, true, true);
        device(u, name + "-tok");
        return u;
    }

    User user(String name, Role role, Status status) {
        seq++;
        return userRepository.save(User.builder().studentNo("2026" + (1000 + seq)).name(name).password("pw")
                .department("체육").phone("010-0000-" + (1000 + seq)).joinTerm("2026-1").role(role).status(status)
                .build());
    }

    void device(User u, String token) {
        tokenRepository.save(FcmToken.builder().user(u).token(token).deviceType("IOS").build());
    }

    void settings(User u, boolean poll, boolean settlement, boolean activity) {
        UserNotificationSetting s = settingRepository.findByUser(u)
                .orElseGet(() -> UserNotificationSetting.builder().user(u).build());
        s.update(poll, settlement, activity);
        settingRepository.save(s);
    }

    Group group(DayOfWeek day, TimeSlot slot) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(slot).build());
    }

    void join(Group group, User... users) {
        for (User u : users) {
            ReflectionTestUtils.setField(u, "groupId", group.getId());
            userRepository.save(u);
        }
    }

    Activity activity(Group group) {
        return activityRepository.save(Activity.builder().group(group).activityDate(DAY)
                .activityType(ActivityType.REGULAR).createdBy(CreatedBy.AUTO).build());
    }

    TransportGroup car(Activity activity, User... riders) {
        TransportGroup car = transportGroupRepository.save(
                TransportGroup.builder().activity(activity).groupNumber(1).build());
        for (User u : riders) {
            transportMemberRepository.save(TransportMember.builder().transportGroup(car).user(u).build());
        }
        return car;
    }

    static TaxiSettlementRequest settlementRequest(int total, boolean notify) {
        TaxiSettlementRequest r = new TaxiSettlementRequest();
        ReflectionTestUtils.setField(r, "totalAmount", total);
        ReflectionTestUtils.setField(r, "accountBank", "국민은행");
        ReflectionTestUtils.setField(r, "accountNumber", "123456-01-234567");
        ReflectionTestUtils.setField(r, "sendNotification", notify);
        return r;
    }

    static PollRequest pollRequest(String title, boolean notify) {
        PollRequest r = new PollRequest();
        ReflectionTestUtils.setField(r, "title", title);
        ReflectionTestUtils.setField(r, "options", List.of("토요일", "일요일"));
        ReflectionTestUtils.setField(r, "sendNotification", notify);
        return r;
    }

    /** 매시 정각 작업을 그 시각에 돌린 것과 같다 (운영처럼 읽기 전용 트랜잭션 안에서) */
    void remindAt(int hour) {
        TransactionTemplate readOnly = new TransactionTemplate(txManager);
        readOnly.setReadOnly(true);
        readOnly.executeWithoutResult(status -> ReflectionTestUtils.invokeMethod(
                scheduler, "sendActivityReminderNotification", DAY, LocalTime.of(hour, 0)));
    }

    List<String> sentTokens() {
        return firebase.sent.stream().map(FakeFirebase.Sent::token).toList();
    }
}
