package com.smash.api.duesround;

import com.smash.api.activity.ActivityDayPlanner;
import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushDispatcher;
import com.smash.api.semester.SemesterService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.activity.ActivityScheduleRepository;
import com.smash.domain.activity.FreePeriod;
import com.smash.domain.activity.FreePeriodRepository;
import com.smash.domain.duesround.*;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.semester.Semester;
import com.smash.domain.semester.SemesterRepository;
import com.smash.domain.user.*;
import jakarta.persistence.EntityManager;
import jakarta.persistence.EntityManagerFactory;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.mockito.Mockito;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.aop.framework.ProxyFactory;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.AnnotationTransactionAttributeSource;
import org.springframework.transaction.interceptor.TransactionInterceptor;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.Base64;
import java.util.List;

/**
 * 회비 회차 통합 테스트의 공통 준비 (진짜 DB(H2)).
 * 테스트를 감싸는 트랜잭션이 없다 (NOT_SUPPORTED): 동시 요청과 유니크 제약 위반을 진짜 커밋으로 확인하려고.
 * 그래서 매 테스트가 끝나면 모든 테이블을 비운다. 오늘은 2026-10-26(월)로 고정한다.
 */
@DataJpaTest(properties = "spring.jpa.properties.hibernate.generate_statistics=true")
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Transactional(propagation = Propagation.NOT_SUPPORTED)
abstract class DuesTestBase {

    static final LocalDate TODAY = LocalDate.of(2026, 10, 26);

    @Autowired DuesRoundRepository roundRepository;
    @Autowired DuesRoundAmountRepository amountRepository;
    @Autowired DuesRoundPaymentRepository paymentRepository;
    @Autowired DuesReminderLogRepository logRepository;
    @Autowired GroupAccountRepository accountRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired UserRepository userRepository;
    @Autowired FcmTokenRepository fcmTokenRepository;
    @Autowired ActivityScheduleRepository scheduleRepository;
    @Autowired FreePeriodRepository freePeriodRepository;
    @Autowired SemesterRepository semesterRepository;
    @Autowired PlatformTransactionManager txManager;
    @Autowired EntityManager em;
    @Autowired EntityManagerFactory emf;

    MutableClock clock = new MutableClock(TODAY);
    FcmService fcmService = Mockito.mock(FcmService.class);

    SemesterService semesterService;
    ActivityDayPlanner planner;
    DuesTargetService targetService;
    DuesPaymentService paymentService;
    DuesRoundService roundService;
    MyDuesService myDuesService;
    GroupAccountService accountService;
    DuesPushService pushService;
    DuesRoundFacade facade;

    private int seq = 0;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @BeforeEach
    void wire() {
        clock.set(TODAY);
        semesterService = new SemesterService(semesterRepository);
        planner = new ActivityDayPlanner(scheduleRepository, freePeriodRepository, semesterService);
        targetService = tx(new DuesTargetService(amountRepository, paymentRepository, groupRepository, userRepository));
        paymentService = new DuesPaymentService(paymentRepository, clock);
        roundService = tx(new DuesRoundService(roundRepository, amountRepository, paymentRepository, logRepository,
                groupRepository, userRepository, semesterRepository, planner, targetService, paymentService, clock));
        myDuesService = new MyDuesService(userRepository, groupRepository, roundRepository, amountRepository,
                paymentRepository, accountRepository, paymentService, clock);
        accountService = tx(new GroupAccountService(accountRepository, groupRepository));
        pushService = pushService(new PushDispatcher(txManager) {
            @Override
            public void dispatch(String what, Runnable task) {
                task.run(); // 무엇을 누구에게 보내는지만 보는 시험은 그 자리에서 보낸다. 따로 보내기는 DuesPushAsyncTest가 본다
            }
        });
        facade = new DuesRoundFacade(roundService, pushService, clock);
    }

    DuesPushService pushService(PushDispatcher dispatcher) {
        return new DuesPushService(roundRepository, logRepository, targetService, groupRepository,
                userRepository, semesterRepository, fcmTokenRepository, fcmService, dispatcher);
    }

    /** 운영에서는 스프링이 @Transactional을 적용해 주므로, 직접 만든 서비스에도 같은 프록시를 씌운다 */
    @SuppressWarnings("unchecked")
    private <T> T tx(T target) {
        ProxyFactory factory = new ProxyFactory(target);
        factory.setProxyTargetClass(true);
        factory.addAdvice(new TransactionInterceptor(txManager, new AnnotationTransactionAttributeSource()));
        return (T) factory.getProxy();
    }

    @AfterEach
    void cleanAll() {
        paymentRepository.deleteAll();
        logRepository.deleteAll();
        amountRepository.deleteAll();
        roundRepository.deleteAll();
        accountRepository.deleteAll();
        fcmTokenRepository.deleteAll();
        userRepository.deleteAll();
        groupRepository.deleteAll();
        scheduleRepository.deleteAll();
        freePeriodRepository.deleteAll();
        semesterRepository.deleteAll();
    }

    // ---------------------------------------------------------------- 준비 도우미

    Group group(DayOfWeek day, TimeSlot slot) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(slot).build());
    }

    /** 월~금 모두 활성 일정 */
    void activateAllDays() {
        for (DayOfWeek day : DayOfWeek.values()) {
            scheduleRepository.save(ActivitySchedule.builder()
                    .dayOfWeek(day).timeSlot(TimeSlot.SLOT_13_15).isActive(true).build());
        }
    }

    void schedule(DayOfWeek day, boolean active) {
        scheduleRepository.save(ActivitySchedule.builder()
                .dayOfWeek(day).timeSlot(TimeSlot.SLOT_13_15).isActive(active).build());
    }

    User user(String name, Status status, Role role, Group group) {
        seq++;
        User u = User.builder()
                .studentNo("2026" + String.format("%04d", seq)).name(name).password("pw")
                .department("체육").phone("010-1111-1111").joinTerm("2026-2")
                .role(role).status(status).build();
        if (group != null) {
            u.assignGroup(group.getId());
        }
        return userRepository.save(u);
    }

    User member(String name, Group group) {
        return user(name, Status.ACTIVE, Role.MEMBER, group);
    }

    User admin(String name) {
        return user(name, Status.ACTIVE, Role.ADMIN, null);
    }

    void token(User user) {
        fcmTokenRepository.save(FcmToken.builder().user(user).token("t-" + user.getId()).deviceType("ios").build());
    }

    void freePeriod(LocalDate start, LocalDate end) {
        freePeriodRepository.save(FreePeriod.builder().startDate(start).endDate(end).build());
    }

    void semester(LocalDate start, LocalDate end) {
        semesterRepository.save(Semester.builder().startDate(start).endDate(end).build());
    }

    static DuesRoundRequest request(String name, LocalDate start, LocalDate end, LocalDate due) {
        DuesRoundRequest r = new DuesRoundRequest();
        r.setName(name);
        r.setStartDate(start);
        r.setEndDate(end);
        r.setDueDate(due);
        return r;
    }

    static DuesRoundRequest.AmountItem amount(DayOfWeek day, int amount) {
        DuesRoundRequest.AmountItem item = new DuesRoundRequest.AmountItem();
        item.setDayOfWeek(day);
        item.setAmount(amount);
        return item;
    }

    static LocalDate d(int m, int day) {
        return LocalDate.of(2026, m, day);
    }

    /** 11/2(월)~11/27(금) 회차를 만든다 (모든 요일 4회, 13,000원) */
    DuesRoundResponses.Summary novemberRound() {
        return roundService.create(request("11월 1차", d(11, 2), d(11, 27), d(11, 20)));
    }

    /** 검증 없이 회차와 요일별 금액을 직접 넣는다 (기한이나 기간 규칙과 무관한 준비용) */
    DuesRound rawRound(String name, LocalDate start, LocalDate end, LocalDate due, int amountForAllDays) {
        DuesRound round = roundRepository.save(DuesRound.builder().name(name).startDate(start).endDate(end)
                .dueDate(due).baseFee(5000).perSessionFee(2000).build());
        for (DayOfWeek day : DayOfWeek.values()) {
            amountRepository.save(DuesRoundAmount.builder().roundId(round.getId()).dayOfWeek(day)
                    .sessionCount(4).amount(amountForAllDays).build());
        }
        return round;
    }

    List<DuesRoundPayment> payments() {
        return paymentRepository.findAll();
    }
}
