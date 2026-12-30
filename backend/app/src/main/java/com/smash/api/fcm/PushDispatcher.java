package com.smash.api.fcm;

import jakarta.annotation.PreDestroy;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.Duration;
import java.util.List;
import java.util.Set;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * 요청에서 시작된 알림을 요청과 따로 보내는 곳. 여러 알림이 스레드와 대기열 하나를 함께 쓴다.
 * 스케줄러가 보내는 알림(매일 09시 회비, 매시 정각 활동 마감)은 쓰지 않는다.
 *
 * - 트랜잭션 안에서 부르면 커밋된 뒤에 넘긴다. 롤백되면 버린다.
 * - 스레드와 대기열에 상한이 있다. 대기열이 차거나 종료 중이면 버리지 않고 <b>부른 요청이 직접 보낸다</b>
 *   (그 요청만 예전처럼 느려진다).
 * - 서버가 종료될 때 보내던 것과 기다리던 것을 정해진 시간까지 마친다. 못 마치면 무엇을 못 보냈는지 로그에 남긴다.
 * - 실행기를 스프링 빈으로 만들지 않고 @EnableAsync도 쓰지 않는다: Executor 빈이 생기면 스프링 부트의 기본 실행기가 사라져
 *   다른 기능의 실행 방식이 바뀐다.
 */
@Slf4j
@Component
public class PushDispatcher {

    static final int THREADS = 2;
    static final int QUEUE_CAPACITY = 20; // 한 칸은 부원 한 명이 아니라 알림 한 건(회차 시작 한 번, 독촉 한 번)이다
    /** 웹 서버가 처리 중인 요청을 기다리는 시간(기본 30초)과 더해도 systemd 기본 종료 제한(90초)보다 짧아야 한다 */
    static final Duration SHUTDOWN_WAIT = Duration.ofSeconds(40);

    private final TransactionTemplate outsideTransaction;
    private final ThreadPoolExecutor executor;
    private final Duration shutdownWait;
    private final Set<Job> unfinished = ConcurrentHashMap.newKeySet();

    @Autowired
    public PushDispatcher(PlatformTransactionManager transactionManager) {
        this(transactionManager, THREADS, QUEUE_CAPACITY, SHUTDOWN_WAIT);
    }

    public PushDispatcher(PlatformTransactionManager transactionManager, int threads, int queueCapacity,
                          Duration shutdownWait) {
        this.outsideTransaction = new TransactionTemplate(transactionManager);
        this.outsideTransaction.setPropagationBehavior(TransactionDefinition.PROPAGATION_NOT_SUPPORTED);
        this.shutdownWait = shutdownWait;
        AtomicInteger number = new AtomicInteger();
        this.executor = new ThreadPoolExecutor(threads, threads, 60, TimeUnit.SECONDS,
                new ArrayBlockingQueue<>(queueCapacity),
                task -> new Thread(task, "push-" + number.incrementAndGet()));
        this.executor.allowCoreThreadTimeOut(true); // 보낼 것이 없으면 스레드도 없다
    }

    /**
     * @param what 로그에 남길 설명. id만 넣는다 (이름, 학번, 금액, 계좌, 기기 토큰 금지)
     * @param task 엔티티가 아니라 id 같은 값만 담아야 한다. 필요한 조회는 task 안에서 한다
     */
    public void dispatch(String what, Runnable task) {
        Job job = new Job(what, task);
        if (!TransactionSynchronizationManager.isActualTransactionActive()) {
            submit(job);
            return;
        }
        TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
            @Override
            public void afterCommit() {
                submit(job);
            }
        });
    }

    private void submit(Job job) {
        unfinished.add(job);
        try {
            executor.execute(job);
        } catch (RejectedExecutionException e) {
            log.warn("알림 대기열이 찼거나 종료 중이라 요청 안에서 바로 보냅니다: {}", job.what);
            // 커밋 직후(afterCommit)에는 끝난 트랜잭션이 아직 묶여 있어 쓰기가 저장되지 않는다. 떼어 놓고 실행한다
            outsideTransaction.executeWithoutResult(status -> job.run());
        }
    }

    /** 새로 받지 않고, 받은 것은 정해진 시간까지 마친다 */
    @PreDestroy
    public void shutdown() {
        executor.shutdown();
        boolean finished = false;
        try {
            finished = executor.awaitTermination(shutdownWait.toMillis(), TimeUnit.MILLISECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
        if (!finished) {
            List<String> left = unfinished.stream().map(job -> job.what).sorted().toList();
            log.error("알림을 다 보내지 못하고 종료합니다: {}", left);
            executor.shutdownNow();
        }
    }

    private final class Job implements Runnable {
        private final String what;
        private final Runnable task;

        private Job(String what, Runnable task) {
            this.what = what;
            this.task = task;
        }

        @Override
        public void run() {
            try {
                PushTally.count(what, task);
            } catch (Exception e) {
                // 예외 메시지에는 이름이나 기기 토큰이 섞일 수 있어 종류만 남긴다
                log.error("알림 처리 실패: {}, 오류={}", what, e.getClass().getSimpleName());
            } finally {
                unfinished.remove(this);
            }
        }
    }
}
