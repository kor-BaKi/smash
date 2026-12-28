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

    /** 첫 요청(날짜로 이월)이 커밋하기 전에 둘째 요청을 시작한다. 둘째는 첫 요청이 끝나기를 기다렸다가 거절된다 */
    private void secondIsRejected(Supplier<String> secondTarget) {
        CompletableFuture<Void> second = tx.execute(status -> {
            service.participate(me.getId(), wednesday.getId(), request("\"targetDate\":\"" + monday + "\""));
            CompletableFuture<Void> f = CompletableFuture.runAsync(() -> {
                String target = secondTarget.get();
                tx.executeWithoutResult(s -> service.participate(me.getId(), tuesday.getId(), request(target)));
            });
            sleep(400); // 둘째 요청이 부원 잠금에서 기다리게 한다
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

    private void setCancelled(Activity a, boolean value) {
        try {
            service.updateActivity(a.getId(), new ObjectMapper().readValue("{\"isCancelled\":" + value + "}", ActivityUpdateRequest.class));
        } catch (java.io.IOException e) {
            throw new IllegalStateException(e);
        }
    }

    private boolean fulfilledOnceOn(LocalDate date) {
        return participationRepository.findUsedCarryoverDates(me.getId(), date, date).size()
                + participationRepository.findRegularDates(java.util.List.of(me.getId()), java.util.List.of(date)).size() == 1;
    }

    /** later가 커밋하기 전에 수요일 활동을 복구한다. 복구는 기다렸다가 나중 선택을 보고 이월을 되살리지 않는다 */
    private void restoreWaitsFor(Runnable later) {
        tx.executeWithoutResult(s -> service.participate(me.getId(), wednesday.getId(), request("\"targetDate\":\"" + monday + "\"")));
        tx.executeWithoutResult(s -> setCancelled(wednesday, true));
        CompletableFuture<Void> restore = tx.execute(status -> {
            later.run();
            CompletableFuture<Void> f = CompletableFuture.runAsync(() -> tx.executeWithoutResult(s -> setCancelled(wednesday, false)));
            sleep(400);
            assertThat(f).isNotDone();
            return f;
        });
        restore.join();
        assertThat(fulfilledOnceOn(monday)).isTrue();
        assertThat(participationRepository.existsByActivityAndUser(wednesday, me)).isFalse();
    }

    @Test
    @DisplayName("다른 이월에 다시 쓰는 중에 활동을 복구해도 한 날짜는 한 번만 쓰이고 나중 선택이 남는다")
    void restoreDuringCarryover() {
        restoreWaitsFor(() -> service.participate(me.getId(), tuesday.getId(), request("\"targetDate\":\"" + monday + "\"")));
    }

    @Test
    @DisplayName("그날 정규 참여를 하는 중에 활동을 복구해도 한 날짜는 한 번만 쓰이고 나중 선택이 남는다")
    void restoreDuringRegular() {
        Activity mon = regular(mon13, monday);
        restoreWaitsFor(() -> service.participate(me.getId(), mon.getId(), regularRequest()));
    }

    @Test
    @DisplayName("활동을 복구하는 중에 같은 날짜를 다시 쓰려 하면 기다렸다가 거절된다")
    void carryoverDuringRestore() {
        tx.executeWithoutResult(s -> service.participate(me.getId(), wednesday.getId(), request("\"targetDate\":\"" + monday + "\"")));
        tx.executeWithoutResult(s -> setCancelled(wednesday, true));
        CompletableFuture<Void> later = tx.execute(status -> {
            setCancelled(wednesday, false);
            CompletableFuture<Void> f = CompletableFuture.runAsync(() -> tx.executeWithoutResult(s ->
                    service.participate(me.getId(), tuesday.getId(), request("\"targetDate\":\"" + monday + "\""))));
            sleep(400);
            assertThat(f).isNotDone();
            return f;
        });
        assertThatThrownBy(later::join).cause().isInstanceOf(BusinessException.class)
                .extracting("code").isEqualTo("INVALID_CARRYOVER_TARGET");
        assertThat(fulfilledOnceOn(monday)).isTrue();
    }

    private static ParticipationRequest regularRequest() {
        try {
            return new ObjectMapper().readValue("{\"type\":\"REGULAR\"}", ParticipationRequest.class);
        } catch (java.io.IOException e) {
            throw new IllegalStateException(e);
        }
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
