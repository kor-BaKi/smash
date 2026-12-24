package com.smash.api.fcm;

import com.smash.domain.activity.Activity;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.transport.TransportGroup;
import com.smash.domain.user.User;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.Duration;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * 정산과 투표 알림을 커밋 뒤에 요청과 따로 보내기 (진짜 DB, 진짜 실행기).
 * 기다림은 모두 래치와 종료 대기로 한다. 걸린 시간을 재지 않는다 (숫자는 멈춤을 막는 상한이다)
 */
class PushAsyncTest extends PushTestBase {

    private static final long LIMIT = 10; // 초. 바르게 동작하면 여기까지 기다리는 일이 없다

    enum Kind { SETTLEMENT, POLL }

    private final CountDownLatch gate = new CountDownLatch(1);
    private User payer;
    private User rider;
    private Activity activity;
    private TransportGroup car;

    @BeforeEach
    void setUpCar() {
        payer = member("김결제");
        rider = member("이동승");
        settings(payer, false, true, true); // 두 알림 모두 이동승 한 명에게만 간다
        activity = activity(group(DayOfWeek.MON, TimeSlot.SLOT_13_15));
        car = car(activity, payer, rider);
    }

    @AfterEach
    void openGate() {
        gate.countDown();
    }

    private void create(Kind kind) {
        if (kind == Kind.SETTLEMENT) {
            settlementService.create(activity.getId(), car.getId(), settlementRequest(13000, true), payer.getId());
        } else {
            pollService.create(payer.getId(), pollRequest("회식", true));
        }
    }

    private long saved(Kind kind) {
        return kind == Kind.SETTLEMENT ? settlementRepository.count() : pollRepository.count();
    }

    private void waitGate() throws InterruptedException {
        gate.await(LIMIT, TimeUnit.SECONDS);
    }

    @ParameterizedTest
    @EnumSource(Kind.class)
    @DisplayName("발송이 막혀 있어도 바로 돌아오고, 발송은 다른 스레드에서 끝난다")
    void returnsBeforeSending(Kind kind) {
        firebase.onSend = token -> waitGate();

        create(kind);

        assertThat(firebase.sent).isEmpty();
        assertThat(saved(kind)).isOne();
        gate.countDown();
        finishSending();
        assertThat(sentTokens()).containsExactly("이동승-tok");
        assertThat(firebase.threads).allMatch(name -> name.startsWith("push-"));
    }

    @ParameterizedTest
    @EnumSource(Kind.class)
    @DisplayName("보내는 때에는 이미 커밋돼 있어 다른 연결에서도 보인다")
    void sendsAfterCommit(Kind kind) {
        List<Long> visible = Collections.synchronizedList(new ArrayList<>());
        firebase.onSend = token -> visible.add(saved(kind));

        new TransactionTemplate(txManager).executeWithoutResult(status -> {
            create(kind);
            // 커밋 전에 맡기는 잘못이면 여기서 이미 보냈다. 종료 대기로 맡긴 것이 다 끝난 뒤에 본다
            dispatcher.shutdown();
            assertThat(firebase.sent).isEmpty();
        });

        // 종료 뒤에 온 것은 버리지 않고 부른 쪽이 커밋 직후에 보낸다
        assertThat(sentTokens()).containsExactly("이동승-tok");
        assertThat(visible).containsExactly(1L);
    }

    @ParameterizedTest
    @EnumSource(Kind.class)
    @DisplayName("저장이 취소되면(롤백) 한 건도 가지 않는다")
    void rollback_nothingSent(Kind kind) {
        new TransactionTemplate(txManager).executeWithoutResult(status -> {
            create(kind);
            status.setRollbackOnly();
        });
        finishSending();

        assertThat(saved(kind)).isZero();
        assertThat(firebase.sent).isEmpty();
    }

    @ParameterizedTest
    @EnumSource(Kind.class)
    @DisplayName("발송이 모두 실패해도, 대기열이 차서 요청이 직접 보내다 실패해도 저장은 성공한다")
    void failure_keepsSaved(Kind kind) throws Exception {
        firebase.onSend = token -> {
            throw new IllegalStateException("firebase");
        };
        dispatcher = new PushDispatcher(txManager, 1, 1, Duration.ofSeconds(LIMIT));
        wireServices();
        CountDownLatch running = new CountDownLatch(1);
        Runnable block = () -> {
            running.countDown();
            try {
                waitGate();
            } catch (InterruptedException e) {
                throw new IllegalStateException(e);
            }
        };
        dispatcher.dispatch("도는 일", block);
        running.await(LIMIT, TimeUnit.SECONDS);
        dispatcher.dispatch("기다리는 일", block);

        create(kind);

        assertThat(firebase.timeouts).hasSize(1); // 요청이 직접 보내려고 했다
        assertThat(saved(kind)).isOne();
    }

    @Test
    @DisplayName("기다리는 사이에 결제자가 정산을 지웠으면 보내지 않는다")
    void settlementDeleted_notSent() {
        dispatcher = new PushDispatcher(txManager, 1, 5, Duration.ofSeconds(LIMIT));
        wireServices();
        dispatcher.dispatch("막는 일", () -> {
            try {
                waitGate();
            } catch (InterruptedException e) {
                throw new IllegalStateException(e);
            }
        });

        create(Kind.SETTLEMENT);
        settlementService.delete(settlementRepository.findAll().getFirst().getId(), payer.getId());
        gate.countDown();
        finishSending();

        assertThat(firebase.sent).isEmpty();
    }
}
