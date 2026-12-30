package com.smash.api.transport;

import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushDispatcher;
import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.*;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.transport.*;
import com.smash.domain.user.*;
import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.LocalDate;
import java.util.Base64;
import java.util.List;
import java.util.concurrent.*;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;

/**
 * 진짜 DB(H2)에서 재배정과 초기화 보호를 확인한다. 테스트마다 실제로 커밋해서(트랜잭션 없음) 롤백과 잠금이 실제로 일어나게 한다.
 * H2의 FOR UPDATE 잠금으로 확인하는 것이라, 운영 MySQL의 잠금 동작은 같은 설계를 따르지만 이 테스트가 직접 증명하지는 않는다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Transactional(propagation = Propagation.NOT_SUPPORTED)
@Import({TransportService.class, TransportPushService.class, TaxiSettlementService.class, PushDispatcher.class,
        com.smash.config.ClockConfig.class})
class TransportSettlementGuardIntegrationTest {

    @Autowired TransportService transportService;
    @Autowired TaxiSettlementService settlementService;
    @Autowired TransportGroupRepository groupRepository;
    @Autowired TransportMemberRepository memberRepository;
    @Autowired TaxiSettlementRepository settlementRepository;
    @Autowired TaxiSettlementPaymentRepository paymentRepository;
    @Autowired ActivityRepository activityRepository;
    @Autowired GroupRepository clubGroupRepository;
    @Autowired UserRepository userRepository;
    @Autowired PlatformTransactionManager txManager;
    @Autowired EntityManager em;
    @MockitoBean FcmService fcmService;

    private TransactionTemplate tx;
    private Activity activity;
    private final java.util.List<User> users = new java.util.ArrayList<>();

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @BeforeEach
    void setUp() {
        tx = new TransactionTemplate(txManager);
        Group club = clubGroupRepository.save(Group.builder()
                .dayOfWeek(DayOfWeek.THU).timeSlot(TimeSlot.SLOT_13_15).build());
        activity = activityRepository.save(Activity.builder()
                .group(club).activityDate(LocalDate.of(2026, 12, 10))
                .activityType(ActivityType.REGULAR).createdBy(CreatedBy.AUTO).build());
        for (int i = 1; i <= 6; i++) {
            users.add(userRepository.save(User.builder()
                    .studentNo("2026" + i).name("부원" + i).password("pw").department("체육")
                    .phone("010-0000-000" + i).joinTerm("2026-1").role(Role.MEMBER).status(Status.ACTIVE).build()));
        }
    }

    @AfterEach
    void clean() {
        paymentRepository.deleteAll();
        settlementRepository.deleteAll();
        memberRepository.deleteAll();
        groupRepository.deleteAll();
        activityRepository.deleteAll();
        userRepository.deleteAll();
        clubGroupRepository.deleteAll();
        users.clear();
    }

    private TransportGroupRequest assignment(int... userIndexes) {
        TransportGroupRequest request = new TransportGroupRequest();
        TransportGroupRequest.Group g = new TransportGroupRequest.Group();
        set(g, "memberIds", java.util.Arrays.stream(userIndexes).mapToObj(i -> users.get(i).getId()).toList());
        set(request, "groups", List.of(g));
        return request;
    }

    private static void set(Object target, String field, Object value) {
        try {
            var f = target.getClass().getDeclaredField(field);
            f.setAccessible(true);
            f.set(target, value);
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    private TaxiSettlementRequest settlementRequest() {
        TaxiSettlementRequest r = new TaxiSettlementRequest();
        set(r, "totalAmount", 12000);
        set(r, "accountBank", "국민은행");
        set(r, "accountNumber", "123456-01-234567");
        set(r, "sendNotification", false);
        return r;
    }

    private TransportGroup firstGroup() {
        return groupRepository.findByActivityOrderByGroupNumber(activity).getFirst();
    }

    private void register() {
        TransportGroup group = firstGroup();
        settlementService.create(activity.getId(), group.getId(), settlementRequest(), users.get(0).getId());
    }

    private void assertUntouched(int groups, int members) {
        assertThat(groupRepository.count()).isEqualTo(groups);
        assertThat(memberRepository.count()).isEqualTo(members);
        assertThat(settlementRepository.count()).isEqualTo(1);
    }

    @Test
    @DisplayName("정산이 없으면 재배정과 초기화가 정상 동작한다")
    void noSettlement_works() {
        transportService.assign(activity.getId(), assignment(0, 1, 2, 3));
        assertThat(groupRepository.count()).isEqualTo(1);
        assertThat(memberRepository.count()).isEqualTo(4);

        transportService.assign(activity.getId(), assignment(0, 1));
        assertThat(memberRepository.count()).isEqualTo(2);

        transportService.reset(activity.getId());
        assertThat(groupRepository.count()).isZero();
        assertThat(memberRepository.count()).isZero();
    }

    @Test
    @DisplayName("정산이 있으면 재배정은 SETTLEMENT_EXISTS로 거절되고 호차, 멤버, 정산이 하나도 지워지지 않는다")
    void reassign_withSettlement_rejected_nothingDeleted() {
        transportService.assign(activity.getId(), assignment(0, 1, 2));
        register();

        Throwable thrown = catchThrowable(() -> transportService.assign(activity.getId(), assignment(3, 4)));

        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo("SETTLEMENT_EXISTS");
        assertUntouched(1, 3);
        assertThat(paymentRepository.count()).isEqualTo(2);
    }

    @Test
    @DisplayName("정산이 있으면 초기화도 거절되고 아무것도 지워지지 않는다")
    void reset_withSettlement_rejected_nothingDeleted() {
        transportService.assign(activity.getId(), assignment(0, 1, 2));
        register();

        Throwable thrown = catchThrowable(() -> transportService.reset(activity.getId()));

        assertThat(((BusinessException) thrown).getCode()).isEqualTo("SETTLEMENT_EXISTS");
        assertUntouched(1, 3);
    }

    @Test
    @DisplayName("호차가 여러 개일 때 마지막 호차에만 정산이 있어도 재배정과 초기화는 거절되고 모두 그대로다")
    void settlementOnLastGroup_blocksAll() {
        TransportGroupRequest two = new TransportGroupRequest();
        TransportGroupRequest.Group g1 = new TransportGroupRequest.Group();
        TransportGroupRequest.Group g2 = new TransportGroupRequest.Group();
        set(g1, "memberIds", List.of(users.get(0).getId(), users.get(1).getId()));
        set(g2, "memberIds", List.of(users.get(2).getId(), users.get(3).getId()));
        set(two, "groups", List.of(g1, g2));
        transportService.assign(activity.getId(), two);
        TransportGroup second = groupRepository.findByActivityOrderByGroupNumber(activity).get(1);
        settlementService.create(activity.getId(), second.getId(), settlementRequest(), users.get(2).getId());

        for (Runnable change : List.<Runnable>of(
                () -> transportService.assign(activity.getId(), assignment(4, 5)),
                () -> transportService.reset(activity.getId()))) {
            Throwable thrown = catchThrowable(change::run);
            assertThat(((BusinessException) thrown).getCode()).isEqualTo("SETTLEMENT_EXISTS");
            assertUntouched(2, 4);
        }
    }

    @Test
    @DisplayName("결제자가 정산을 삭제하면 다시 재배정과 초기화를 할 수 있다")
    void afterSettlementDeleted_canChangeAgain() {
        transportService.assign(activity.getId(), assignment(0, 1, 2));
        register();
        Long settlementId = settlementRepository.findAll().getFirst().getId();
        settlementService.delete(settlementId, users.get(0).getId());

        transportService.assign(activity.getId(), assignment(3, 4));
        assertThat(memberRepository.count()).isEqualTo(2);
        transportService.reset(activity.getId());
        assertThat(groupRepository.count()).isZero();
    }

    @Test
    @DisplayName("초기화 도중 삭제가 실패하면 전부 취소되어 멤버만 지워지지 않는다 (@Transactional)")
    void reset_midwayFailure_rollsBackMembers() {
        transportService.assign(activity.getId(), assignment(0, 1, 2));
        register();
        // 보호 검사를 일부러 비켜 가서(정산이 없다고 답하게 만들어) 호차 삭제가 외래 키로 실패하는 상황을 만든다
        TaxiSettlementRepository blind = org.mockito.Mockito.mock(TaxiSettlementRepository.class);
        when(blind.findByTransportGroupIn(any())).thenReturn(List.of());
        TransportService unguarded = new TransportService(
                groupRepository, memberRepository, activityRepository, userRepository, blind,
                org.mockito.Mockito.mock(TransportPushService.class), clubGroupRepository);
        // 프록시가 아닌 객체라 직접 트랜잭션으로 감싸 @Transactional과 같은 조건을 만든다
        Throwable thrown = catchThrowable(() -> tx.executeWithoutResult(s -> unguarded.reset(activity.getId())));

        assertThat(thrown).isNotNull();
        assertUntouched(1, 3); // 멤버 삭제가 취소되었다
    }

    @Test
    @DisplayName("정산 등록이 진행 중(호차 잠금)이면 재배정은 끝날 때까지 기다린 뒤 정산을 보고 거절한다 (경쟁 상황)")
    void raceWithSettlementCreation_isRejected() throws Exception {
        transportService.assign(activity.getId(), assignment(0, 1, 2));
        Long groupId = firstGroup().getId();
        CountDownLatch locked = new CountDownLatch(1);
        ExecutorService pool = Executors.newFixedThreadPool(2);
        try {
            // A: 호차를 잠그고 정산을 등록하는 중 (커밋까지 잠시 걸린다)
            Future<?> creator = pool.submit(() -> tx.executeWithoutResult(s -> {
                TransportGroup g = groupRepository.findByIdForUpdate(groupId).orElseThrow();
                locked.countDown();
                settlementService.create(activity.getId(), g.getId(), settlementRequest(), users.get(0).getId());
                sleep(600);
            }));
            assertThat(locked.await(5, TimeUnit.SECONDS)).isTrue();
            // B: 같은 활동을 재배정하려 한다 (A가 끝나기 전에 시작)
            Future<Throwable> reassigner = pool.submit(() ->
                    catchThrowable(() -> transportService.assign(activity.getId(), assignment(3, 4))));

            creator.get(10, TimeUnit.SECONDS);
            Throwable thrown = reassigner.get(10, TimeUnit.SECONDS);

            assertThat(thrown).isInstanceOf(BusinessException.class);
            assertThat(((BusinessException) thrown).getCode()).isEqualTo("SETTLEMENT_EXISTS");
            assertUntouched(1, 3);
        } finally {
            pool.shutdownNow();
        }
    }

    private static void sleep(long ms) {
        try {
            Thread.sleep(ms);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
