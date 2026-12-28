package com.smash.api.activity;

import org.junit.jupiter.api.BeforeEach;
import java.util.function.Supplier;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import com.smash.api.guarantee.GuaranteeTestBase;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.group.Group;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.User;
import com.smash.scheduler.ActivityScheduler;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.mockito.Mockito;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.LocalDate;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/** 진짜 커밋으로 확인: 같은 날짜를 활동 id와 날짜로 동시에 쓰면 하나만 저장된다 */
@Transactional(propagation = Propagation.NOT_SUPPORTED)
class CarryoverConcurrencyTest extends GuaranteeTestBase {

    @Autowired PlatformTransactionManager txManager;

    @AfterEach
    void clean() {
        participationRepository.deleteAll();
        activityRepository.deleteAll();
        scheduleRepository.deleteAll();
        userRepository.deleteAll();
        groupRepository.deleteAll();
    }

    private final LocalDate monday = LocalDate.of(2099, 6, 8);
    private ActivityService service;
    private User me;
    private Activity tuesday;   // 6/2
    private Activity wednesday; // 6/3
    private TransactionTemplate tx;

    @BeforeEach
    void setUp() {
        activateAllDays();
        today(monday.minusDays(6));
        service = new ActivityService(activityRepository, participationRepository, userRepository,
                Mockito.mock(ActivityScheduler.class), periodService, groupRepository, counter);
        me = user("가", mon13);
        Group tue = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.TUE).timeSlot(TimeSlot.SLOT_13_15).build());
        tuesday = regular(tue, monday.minusDays(6));
        wednesday = regular(wed13, monday.minusDays(5));
        tx = new TransactionTemplate(txManager);
    }

    /** 첫 요청(날짜로 이월)이 커밋하기 전에 둘째 요청을 시작한다. 둘째는 후보 검증은 통과하고 저장에서만 막힌다 */
    private void secondIsRejected(Supplier<String> secondTarget) {
        CompletableFuture<Void> second = tx.execute(status -> {
            service.participate(me.getId(), wednesday.getId(), request("\"targetDate\":\"" + monday + "\""));
            CompletableFuture<Void> f = CompletableFuture.runAsync(() -> {
                String target = secondTarget.get();
                tx.executeWithoutResult(s -> service.participate(me.getId(), tuesday.getId(), request(target)));
            });
            sleep(400); // 둘째 요청이 검증을 지나 유니크 제약에서 기다리게 한다
            assertThat(f).isNotDone();
            return f;
        });

        assertThatThrownBy(second::join).isInstanceOf(CompletionException.class)
                .cause().isInstanceOf(BusinessException.class).extracting("code").isEqualTo("INVALID_CARRYOVER_TARGET");
        assertThat(participationRepository.count()).isEqualTo(1);
    }

    @Test
    @DisplayName("활동이 아직 없는 같은 날짜를 두 활동에서 동시에 쓰면 하나만 저장된다")
    void dateAndDate() {
        secondIsRejected(() -> "\"targetDate\":\"" + monday + "\"");
    }

    @Test
    @DisplayName("날짜로 쓰는 사이에 그날 활동이 만들어져 다른 요청이 활동 id로 써도 하나만 저장된다")
    void dateAndId() {
        secondIsRejected(() -> "\"targetActivityId\":" + regular(mon13, monday).getId());
    }

    private static ParticipationRequest request(String target) {
        try {
            return new ObjectMapper().registerModule(new JavaTimeModule())
                    .readValue("{\"type\":\"CARRYOVER\"," + target + "}", ParticipationRequest.class);
        } catch (Exception e) {
            throw new IllegalStateException(e);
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
