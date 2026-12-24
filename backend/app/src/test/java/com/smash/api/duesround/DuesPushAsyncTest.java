package com.smash.api.duesround;

import ch.qos.logback.classic.Logger;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.core.read.ListAppender;
import com.smash.common.exception.BusinessException;
import com.smash.domain.duesround.DuesReminderLog;
import com.smash.domain.duesround.ReminderKind;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.User;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.slf4j.LoggerFactory;
import org.springframework.boot.autoconfigure.AutoConfigurations;
import org.springframework.boot.autoconfigure.task.TaskExecutionAutoConfiguration;
import org.springframework.boot.autoconfigure.task.TaskSchedulingAutoConfiguration;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.context.annotation.AnnotationConfigApplicationContext;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.Duration;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicBoolean;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.doAnswer;

/**
 * 회비 알림을 응답 뒤에 따로 보내기 (진짜 DB, 진짜 실행기, FcmService만 가짜). 오늘은 2026-10-26.
 * 기다림은 모두 래치와 종료 대기로 한다. 정해진 시간을 재서 통과하는 시험은 없다 (숫자는 멈춤을 막는 상한이다)
 */
class DuesPushAsyncTest extends DuesTestBase {

    private static final long LIMIT = 10; // 초. 바르게 동작하면 여기까지 기다리는 일이 없다

    private final List<DuesPushDispatcher> opened = new ArrayList<>();
    private final CountDownLatch gate = new CountDownLatch(1);
    private final CountDownLatch sending = new CountDownLatch(1);
    private final List<Long> sentTo = Collections.synchronizedList(new ArrayList<>());
    private final List<String> threads = Collections.synchronizedList(new ArrayList<>());
    private ListAppender<ILoggingEvent> logs;

    private DuesPushDispatcher dispatcher;
    private DuesPushService push;
    private DuesRoundFacade asyncFacade;
    private Group mon;
    private Group tue;
    private User a;
    private User b;
    private User c;

    @BeforeEach
    void setUpAsync() {
        logs = new ListAppender<>();
        logs.start();
        logger().addAppender(logs);
        activateAllDays();
        mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        tue = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        a = member("가부원", mon);
        b = member("나부원", mon);
        c = member("다부원", tue);
        for (User u : List.of(a, b, c)) {
            token(u);
        }
        use(open(2, 20, Duration.ofSeconds(LIMIT)));
        onSend(userId -> { });
    }

    @AfterEach
    void closeAll() {
        gate.countDown();
        opened.forEach(DuesPushDispatcher::shutdown);
        logger().detachAppender(logs);
    }

    private static Logger logger() {
        return (Logger) LoggerFactory.getLogger("com.smash.api.duesround");
    }

    private DuesPushDispatcher open(int threadCount, int queue, Duration wait) {
        DuesPushDispatcher d = new DuesPushDispatcher(txManager, threadCount, queue, wait);
        opened.add(d);
        return d;
    }

    private void use(DuesPushDispatcher d) {
        dispatcher = d;
        push = pushService(d);
        asyncFacade = new DuesRoundFacade(roundService, push, clock);
    }

    private interface OnSend {
        void accept(Long userId) throws Exception;
    }

    /** 한 명에게 보낼 때마다 할 일. 끝나야 보낸 것으로 센다 */
    private void onSend(OnSend action) {
        doAnswer(call -> {
            Long userId = call.getArgument(0);
            sending.countDown();
            action.accept(userId);
            threads.add(Thread.currentThread().getName());
            sentTo.add(userId);
            return null;
        }).when(fcmService).sendSettlementNotification(anyLong(), anyString(), anyString(), anyMap());
    }

    private void waitGate(Long ignored) throws InterruptedException {
        await(gate);
    }

    private static void await(CountDownLatch latch) throws InterruptedException {
        latch.await(LIMIT, TimeUnit.SECONDS);
    }

    private DuesRoundRequest november() {
        return request("11월 1차", d(11, 2), d(11, 27), d(11, 20));
    }

    private DuesReminderLog log(ReminderKind kind) {
        return logRepository.findAll().stream().filter(l -> l.getKind() == kind).findFirst().orElseThrow();
    }

    private List<Long> ids(User... users) {
        return java.util.Arrays.stream(users).map(User::getId).toList();
    }

    // ---------------------------------------------------------------- 응답이 먼저

    @Test
    @DisplayName("만들기: 발송이 막혀 있어도 바로 돌아온다. 기록은 이미 있고, 발송은 다른 스레드에서 끝난다")
    void create_returnsBeforeSending() throws Exception {
        onSend(this::waitGate);

        var saved = asyncFacade.create(november());

        assertThat(sentTo).isEmpty();
        assertThat(roundRepository.findById(saved.getId())).isPresent();
        assertThat(log(ReminderKind.START).getSentCount()).isZero();
        gate.countDown();
        dispatcher.shutdown();
        assertThat(sentTo).containsExactlyElementsOf(ids(a, b, c));
        assertThat(threads).allMatch(name -> name.startsWith("dues-push-"));
        assertThat(log(ReminderKind.START).getSentCount()).isEqualTo(3);
    }

    @Test
    @DisplayName("수정으로 시작일이 오늘이 되면: 발송이 막혀 있어도 바로 돌아온다")
    void update_returnsBeforeSending() {
        DuesRoundRequest later = november();
        later.setPayStartDate(d(10, 30));
        Long id = asyncFacade.create(later).getId();
        onSend(this::waitGate);
        DuesRoundRequest today = november();
        today.setPayStartDate(TODAY);

        asyncFacade.update(id, today);

        assertThat(sentTo).isEmpty();
        gate.countDown();
        dispatcher.shutdown();
        assertThat(sentTo).hasSize(3);
    }

    @Test
    @DisplayName("수동 독촉: 발송이 막혀 있어도 대상 인원을 바로 돌려주고, 두 번째 요청은 발송 중에도 409다")
    void manual_returnsBeforeSending() {
        Long id = novemberRound().getId();
        member("토큰없음", mon);
        onSend(this::waitGate);

        assertThat(push.sendManualReminder(id, null, TODAY)).isEqualTo(3);
        assertThat(push.sendManualReminder(id, tue.getId(), TODAY)).isEqualTo(1);

        assertThat(sentTo).isEmpty();
        assertThat(((BusinessException) catchThrowable(() -> push.sendManualReminder(id, null, TODAY))).getCode())
                .isEqualTo("REMINDER_ALREADY_SENT");
        gate.countDown();
        dispatcher.shutdown();
        assertThat(sentTo).containsExactlyInAnyOrderElementsOf(ids(a, b, c, c));
    }

    @Test
    @DisplayName("발송 전에 회차와 기록이 이미 커밋돼 있다")
    void logIsCommittedBeforeSending() {
        List<Boolean> visible = Collections.synchronizedList(new ArrayList<>());
        onSend(userId -> visible.add(roundRepository.count() == 1
                && logRepository.findAll().stream().anyMatch(l -> l.getKind() == ReminderKind.START)));
        Long id = asyncFacade.create(november()).getId();
        dispatcher.shutdown();
        assertThat(visible).containsExactly(true, true, true);

        visible.clear();
        use(open(1, 1, Duration.ofSeconds(LIMIT)));
        onSend(userId -> visible.add(
                logRepository.findAll().stream().anyMatch(l -> l.getKind() == ReminderKind.MANUAL)));
        push.sendManualReminder(id, null, TODAY);
        dispatcher.shutdown();
        assertThat(visible).containsExactly(true, true, true);
    }

    // ---------------------------------------------------------------- 커밋과 롤백

    @Test
    @DisplayName("바깥 트랜잭션이 있으면 커밋된 뒤에 보내고, 롤백되면 기록도 발송도 없다")
    void afterCommitOnly() {
        Long id = novemberRound().getId();
        TransactionTemplate tx = new TransactionTemplate(txManager);
        AtomicBoolean committed = new AtomicBoolean();
        List<Boolean> order = Collections.synchronizedList(new ArrayList<>());
        CountDownLatch tried = new CountDownLatch(1);
        onSend(userId -> {
            order.add(committed.get());
            tried.countDown();
        });

        tx.executeWithoutResult(status -> {
            push.sendManualReminder(id, null, TODAY);
            status.setRollbackOnly();
        });
        assertThat(logRepository.count()).isZero();

        tx.executeWithoutResult(status -> {
            push.sendManualReminder(id, tue.getId(), TODAY);
            // 커밋 전에 보내는 잘못이면 여기서 이미 돌기 시작한다. 바르면 1초를 채우고 지나간다
            try {
                assertThat(tried.await(1, TimeUnit.SECONDS)).isFalse();
            } catch (InterruptedException e) {
                throw new IllegalStateException(e);
            }
            committed.set(true);
        });
        dispatcher.shutdown();

        assertThat(order).containsExactly(true);
        assertThat(sentTo).containsExactly(c.getId()); // 롤백된 전체 독촉은 가지 않았다
    }

    @Test
    @DisplayName("저장이 실패하면 기록도 발송도 없다")
    void saveFails_nothingSent() {
        catchThrowable(() -> asyncFacade.create(request("x", d(11, 27), d(11, 2), d(11, 20))));
        dispatcher.shutdown();
        assertThat(sentTo).isEmpty();
        assertThat(logRepository.count()).isZero();
    }

    // ---------------------------------------------------------------- 한 번만

    private List<Throwable> together(Runnable task) throws Exception {
        ExecutorService pool = Executors.newFixedThreadPool(2);
        CyclicBarrier start = new CyclicBarrier(2);
        try {
            List<Future<Throwable>> results = new ArrayList<>();
            for (int i = 0; i < 2; i++) {
                results.add(pool.submit(() -> {
                    start.await(LIMIT, TimeUnit.SECONDS);
                    return catchThrowable(task::run);
                }));
            }
            List<Throwable> errors = new ArrayList<>();
            for (Future<Throwable> r : results) {
                Throwable t = r.get(LIMIT, TimeUnit.SECONDS);
                if (t != null) {
                    errors.add(t);
                }
            }
            return errors;
        } finally {
            pool.shutdownNow();
        }
    }

    @Test
    @DisplayName("동시에 두 번: 독촉은 하나만 성공하고 하나는 409, 시작 알림도 한 번만 간다")
    void concurrentRequests_sendOnce() throws Exception {
        Long id = novemberRound().getId();

        List<Throwable> errors = together(() -> push.sendManualReminder(id, null, TODAY));
        assertThat(errors).singleElement()
                .satisfies(e -> assertThat(((BusinessException) e).getCode()).isEqualTo("REMINDER_ALREADY_SENT"));
        assertThat(together(() -> push.requestRoundStarted(id, TODAY))).isEmpty();

        dispatcher.shutdown();
        assertThat(sentTo).containsExactlyInAnyOrderElementsOf(ids(a, b, c, a, b, c)); // 독촉 한 번, 시작 알림 한 번
        assertThat(logRepository.count()).isEqualTo(2);
    }

    // ---------------------------------------------------------------- 실패와 그사이의 변화

    @Test
    @DisplayName("한 명이 실패해도 나머지는 가고, 로그에 이름, 학번, 기기 토큰이 없다")
    void oneFailure_othersContinue_logIsClean() {
        String token = "t-" + a.getId();
        onSend(userId -> {
            if (userId.equals(a.getId())) {
                throw new IllegalStateException(a.getName() + " " + a.getStudentNo() + " " + token);
            }
        });

        asyncFacade.create(november());
        dispatcher.shutdown();

        assertThat(sentTo).containsExactlyElementsOf(ids(b, c));
        assertThat(log(ReminderKind.START).getSentCount()).isEqualTo(2);
        assertThat(logs.list).anySatisfy(e -> assertThat(e.getFormattedMessage())
                .contains("전송 실패").contains("userId=" + a.getId()));
        assertThat(logs.list).allSatisfy(e -> {
            assertThat(e.getFormattedMessage()).doesNotContain(a.getName(), a.getStudentNo(), token);
            assertThat(e.getThrowableProxy()).isNull();
        });
    }

    @Test
    @DisplayName("대기하는 사이에 낸 부원에게는 가지 않고, 회차가 지워졌으면 조용히 끝난다")
    void looksUpAgainWhenSending() throws Exception {
        use(open(1, 20, Duration.ofSeconds(LIMIT)));
        Long id = novemberRound().getId();
        Long gone = roundService.create(request("12월", d(11, 30), d(12, 11), d(12, 4))).getId();
        dispatcher.dispatch("막는 일", () -> {
            try {
                await(gate);
            } catch (InterruptedException e) {
                throw new IllegalStateException(e);
            }
        });

        assertThat(push.sendManualReminder(id, mon.getId(), TODAY)).isEqualTo(2);
        push.sendManualReminder(gone, null, TODAY);
        roundService.setPayment(id, a.getId(), true, 1L);
        roundService.delete(gone);
        gate.countDown();
        dispatcher.shutdown();

        assertThat(sentTo).containsExactly(b.getId());
        assertThat(logs.list).isEmpty();
    }

    // ---------------------------------------------------------------- 대기열

    @Test
    @DisplayName("대기열이 차면 버리지 않고 부른 쪽이 직접 보낸다. 커밋 직후라도 그 안의 쓰기가 저장된다")
    void fullQueue_callerSends() throws Exception {
        use(open(1, 1, Duration.ofSeconds(LIMIT)));
        Long id = novemberRound().getId();
        CountDownLatch running = new CountDownLatch(1);
        Runnable block = () -> {
            running.countDown();
            try {
                await(gate);
            } catch (InterruptedException e) {
                throw new IllegalStateException(e);
            }
        };
        dispatcher.dispatch("도는 일", block);
        await(running);
        dispatcher.dispatch("기다리는 일", block);

        new TransactionTemplate(txManager).executeWithoutResult(
                status -> push.sendManualReminder(id, null, TODAY));

        assertThat(sentTo).hasSize(3);
        assertThat(threads).containsOnly(Thread.currentThread().getName());
        assertThat(log(ReminderKind.MANUAL).getSentCount()).isEqualTo(3);
        assertThat(logs.list).singleElement().satisfies(e -> assertThat(e.getFormattedMessage()).contains("대기열"));
    }

    // ---------------------------------------------------------------- 종료

    @Test
    @DisplayName("서버 종료: 보내던 것과 기다리던 것을 마친 뒤에 스프링이 닫힌다")
    void contextClose_waitsForSending() throws Exception {
        AnnotationConfigApplicationContext context = new AnnotationConfigApplicationContext();
        context.registerBean(PlatformTransactionManager.class, () -> txManager);
        context.registerBean(DuesPushDispatcher.class);
        context.refresh();
        use(context.getBean(DuesPushDispatcher.class));
        CountDownLatch closed = new CountDownLatch(1);
        AtomicBoolean closedTooEarly = new AtomicBoolean();
        onSend(userId -> {
            await(gate);
            // 기다리지 않는 잘못이면 곧바로 닫힌다. 바르면 0.5초를 채우고 계속 보낸다
            if (userId.equals(a.getId()) && closed.await(500, TimeUnit.MILLISECONDS)) {
                closedTooEarly.set(true);
            }
        });
        Long id = asyncFacade.create(november()).getId();
        push.sendManualReminder(id, null, TODAY);
        push.sendManualReminder(id, mon.getId(), TODAY); // 스레드가 둘이라 이것은 대기열에 있다
        await(sending);

        gate.countDown();
        context.close();
        closed.countDown();

        assertThat(closedTooEarly).isFalse();
        assertThat(sentTo).hasSize(8);
    }

    @Test
    @DisplayName("서버 종료: 정해진 시간을 넘기면 무엇을 못 보냈는지 남기고 끝낸다. 종료 뒤에 온 것은 부른 쪽이 보낸다")
    void shutdown_timeoutIsLogged() throws Exception {
        use(open(1, 5, Duration.ofMillis(50)));
        onSend(this::waitGate);
        Long id = asyncFacade.create(november()).getId();
        await(sending);
        push.sendManualReminder(id, tue.getId(), TODAY);

        dispatcher.shutdown();

        assertThat(logs.list).anySatisfy(e -> assertThat(e.getFormattedMessage())
                .contains("다 보내지 못하고", "시작 알림 roundId=" + id, "독촉 roundId=" + id + " 범위=" + tue.getId()));
        AtomicBoolean ran = new AtomicBoolean();
        dispatcher.dispatch("늦은 일", () -> ran.set(true));
        assertThat(ran).isTrue();
    }

    // ---------------------------------------------------------------- 바뀌지 않는 것

    @Test
    @DisplayName("09시 작업은 그대로: 부른 스레드에서 시작 알림 다음에 자동 독촉을 차례로 보내고 끝난 뒤 돌아온다")
    void daily_staysOnCallerThread() {
        rawRound("임박", d(10, 1), d(10, 30), TODAY.plusDays(3), 9000);
        roundService.create(request("오늘시작", d(11, 2), d(11, 27), d(11, 20)));
        List<String> bodies = new ArrayList<>();
        doAnswer(call -> {
            threads.add(Thread.currentThread().getName());
            bodies.add(call.getArgument(2));
            return null;
        }).when(fcmService).sendSettlementNotification(anyLong(), anyString(), anyString(), anyMap());

        push.runDaily(TODAY);

        assertThat(bodies).hasSize(6);
        assertThat(bodies.subList(0, 3)).allMatch(x -> x.startsWith("오늘시작 회비는 13,000원이에요."));
        assertThat(bodies.subList(3, 6)).allMatch(x -> x.startsWith("임박 회비 납부 기한이 3일 남았어요."));
        assertThat(threads).containsOnly(Thread.currentThread().getName());
    }

    @EnableScheduling
    static class Scheduling {
    }

    @Test
    @DisplayName("스프링의 기본 실행기와 스케줄러 빈은 이 부품이 있어도 없어도 같다")
    void doesNotReplaceSpringExecutors() {
        ApplicationContextRunner base = new ApplicationContextRunner()
                .withUserConfiguration(Scheduling.class)
                .withConfiguration(AutoConfigurations.of(
                        TaskExecutionAutoConfiguration.class, TaskSchedulingAutoConfiguration.class))
                .withBean(PlatformTransactionManager.class, () -> txManager);
        List<List<String>> names = new ArrayList<>();
        base.run(ctx -> names.add(List.of(ctx.getBeanNamesForType(Executor.class))));
        base.withBean(DuesPushDispatcher.class)
                .run(ctx -> names.add(List.of(ctx.getBeanNamesForType(Executor.class))));

        assertThat(names.get(0)).contains("applicationTaskExecutor", "taskScheduler");
        assertThat(names.get(1)).isEqualTo(names.get(0));
    }
}
