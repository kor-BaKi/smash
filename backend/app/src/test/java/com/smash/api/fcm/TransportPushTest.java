package com.smash.api.fcm;

import com.smash.api.fcm.FakeFirebase.Sent;
import com.smash.api.transport.TransportGroupRequest;
import com.smash.api.transport.TransportPushService;
import com.smash.api.transport.TransportService;
import com.smash.domain.activity.Activity;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.User;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.Clock;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/** 호차 배정 알림: 저장 전과 후를 비교해 호차 번호가 바뀐 사람에게만, 오늘 활동일 때만 */
class TransportPushTest extends PushTestBase {

    TransportService transport;
    Activity activity;
    User a;
    User b;
    User c;
    User d;

    @BeforeEach
    void prepare() {
        today(DAY);
        activity = activity(group(DayOfWeek.FRI, TimeSlot.SLOT_13_15));
        a = member("가");
        b = member("나");
        c = member("다");
        d = member("라");
    }

    private void today(LocalDate date) {
        ZoneId seoul = ZoneId.of("Asia/Seoul");
        Clock clock = Clock.fixed(date.atTime(10, 0).atZone(seoul).toInstant(), seoul);
        transport = tx(new TransportService(transportGroupRepository, transportMemberRepository, activityRepository,
                userRepository, settlementRepository,
                new TransportPushService(transportMemberRepository, activityRepository, fcmService, dispatcher, clock),
                groupRepository));
    }

    private void assign(User[]... cars) {
        transport.assign(activity.getId(), request(cars));
    }

    private static TransportGroupRequest request(User[]... cars) {
        TransportGroupRequest request = new TransportGroupRequest();
        ReflectionTestUtils.setField(request, "groups", Arrays.stream(cars).map(riders -> {
            TransportGroupRequest.Group g = new TransportGroupRequest.Group();
            ReflectionTestUtils.setField(g, "memberIds", Arrays.stream(riders).map(User::getId).toList());
            return g;
        }).toList());
        return request;
    }

    private static User[] car(User... riders) {
        return riders;
    }

    /** 처음 배정하고 그 알림은 비운다. 이후 발송은 요청 안에서 바로 나간다 (종료된 발송기의 규칙) */
    private void given(User[]... cars) {
        assign(cars);
        finishSending();
        firebase.sent.clear();
    }

    private Sent sent(String name, String body) {
        return new Sent(name + "-tok", "호차 배정 안내", body,
                Map.of("type", "ACTIVITY", "activityId", activity.getId().toString()));
    }

    @Test
    @DisplayName("처음 배정: 모두에게 자기 호차 번호가 간다")
    void first() {
        assign(car(a, b), car(c));
        finishSending();
        assertThat(firebase.sent).containsExactlyInAnyOrder(
                sent("가", "오늘 금 1-3시 활동은 1호차예요"),
                sent("나", "오늘 금 1-3시 활동은 1호차예요"),
                sent("다", "오늘 금 1-3시 활동은 2호차예요"));
    }

    @Test
    @DisplayName("다시 저장: 번호가 바뀐 사람, 새로 들어온 사람, 빠진 사람에게만 간다. 같이 타는 사람만 바뀐 사람에게는 가지 않는다")
    void onlyChanged() {
        given(car(a, b), car(c));
        assign(car(a, d), car(b)); // 가: 그대로(동승자만 바뀜), 나: 1→2, 다: 빠짐, 라: 새로
        assertThat(firebase.sent).containsExactlyInAnyOrder(
                sent("나", "오늘 금 1-3시 활동은 2호차예요"),
                sent("라", "오늘 금 1-3시 활동은 1호차예요"),
                sent("다", "오늘 금 1-3시 활동의 호차 배정이 바뀌었어요"));
    }

    @Test
    @DisplayName("똑같이 다시 저장하면 아무에게도 가지 않는다")
    void sameAgain() {
        given(car(a, b), car(c));
        assign(car(b, a), car(c));
        assertThat(firebase.sent).isEmpty();
    }

    @Test
    @DisplayName("어제와 내일 활동, 취소된 활동은 보내지 않는다")
    void notTodayOrCancelled() {
        today(DAY.plusDays(1));
        assign(car(a));
        today(DAY.minusDays(1));
        assign(car(b));
        today(DAY);
        activity.cancel(true);
        activityRepository.save(activity);
        assign(car(c));
        finishSending();
        assertThat(firebase.sent).isEmpty();
    }

    @Test
    @DisplayName("전체 초기화는 알림을 보내지 않고, 초기화 뒤 다시 배정하면 새 배정으로 보낸다")
    void reset() {
        given(car(a, b));
        transport.reset(activity.getId());
        assertThat(firebase.sent).isEmpty();
        assign(car(a));
        assertThat(firebase.sent).containsExactly(sent("가", "오늘 금 1-3시 활동은 1호차예요"));
    }

    @Test
    @DisplayName("활동 알림을 끈 사람에게는 가지 않고, 한 명이 실패해도 나머지에게는 간다")
    void settingsAndFailure() {
        settings(a, true, true, false);
        firebase.onSend = token -> {
            if (token.equals("나-tok")) {
                throw new IllegalStateException("boom");
            }
        };
        assign(car(a, b, c));
        finishSending();
        assertThat(sentTokens()).containsExactly("다-tok");
    }

    @Test
    @DisplayName("커밋된 뒤에만 보낸다: 롤백되거나 저장이 실패하면 가지 않는다")
    void rollback() {
        new TransactionTemplate(txManager).executeWithoutResult(status -> {
            assign(car(a));
            status.setRollbackOnly();
        });
        User ghost = User.builder().build();
        ReflectionTestUtils.setField(ghost, "id", 999_999L);
        assertThatThrownBy(() -> assign(car(a), car(ghost)));
        finishSending();
        assertThat(firebase.sent).isEmpty();
        assertThat(transportMemberRepository.count()).isZero();
    }

    @Test
    @DisplayName("연달아 저장해 앞 알림이 늦게 나가면, 그 사이 바뀐 사람에게 옛 번호를 보내지 않는다")
    void staleIsSkipped() throws Exception {
        // 발송 스레드 두 개를 붙잡아 앞 저장의 알림이 뒤 저장보다 늦게 나가게 한다
        CountDownLatch release = new CountDownLatch(1);
        for (int i = 0; i < PushDispatcher.THREADS; i++) {
            dispatcher.dispatch("붙잡기", () -> {
                try {
                    release.await(5, TimeUnit.SECONDS);
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                }
            });
        }
        assign(car(a, b));
        assign(car(b), car(a));
        release.countDown();
        finishSending();
        assertThat(firebase.sent).containsExactlyInAnyOrder(
                sent("나", "오늘 금 1-3시 활동은 1호차예요"),
                sent("가", "오늘 금 1-3시 활동은 2호차예요"));
        assertThat(List.copyOf(firebase.threads)).allMatch(name -> name.startsWith("push-"));
    }
}
