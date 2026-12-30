package com.smash.api.fcm;

import ch.qos.logback.classic.Logger;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.core.read.ListAppender;
import com.smash.domain.activity.Activity;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.transport.TransportGroup;
import com.smash.domain.user.User;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.slf4j.LoggerFactory;

import java.net.SocketTimeoutException;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/** 한 명에게 보내다 예외가 나도 나머지는 받고, 실패 로그에 개인정보가 없다 */
class PushFailureTest extends PushTestBase {

    private final ListAppender<ILoggingEvent> logs = new ListAppender<>();
    User first;
    User broken;
    User last;

    @BeforeEach
    void setUpPeople() {
        logs.start();
        logger().addAppender(logs);
        first = member("가부원");
        broken = member("나고장");
        last = member("다부원");
        firebase.onSend = token -> {
            if (token.equals("나고장-tok")) {
                throw new IllegalStateException("나고장 " + broken.getStudentNo() + " " + token);
            }
        };
    }

    @AfterEach
    void detach() {
        logger().detachAppender(logs);
    }

    private static Logger logger() {
        return (Logger) LoggerFactory.getLogger("com.smash");
    }

    void assertFailureLogIsClean(String what) {
        assertThat(logs.list).anySatisfy(e -> assertThat(e.getFormattedMessage())
                .contains(what, "userId=" + broken.getId(), "IllegalStateException"));
        assertThat(logs.list).allSatisfy(e -> {
            assertThat(e.getFormattedMessage()).doesNotContain("고장", broken.getStudentNo(), "-tok", "김결제",
                    "6,500", "26000", "123456-01-234567");
            assertThat(e.getThrowableProxy()).isNull();
        });
    }

    @Test
    @DisplayName("투표: 한 명이 실패해도 나머지는 받는다")
    void poll() {
        pollService.create(first.getId(), pollRequest("회식", true));
        finishSending();

        assertThat(sentTokens()).containsExactly("가부원-tok", "다부원-tok");
        assertFailureLogIsClean("투표 알림 전송 실패");
    }

    @Test
    @DisplayName("정산: 한 명이 실패해도 나머지는 받고 정산은 남는다")
    void settlement() {
        User payer = member("김결제");
        Activity activity = activity(group(DayOfWeek.MON, TimeSlot.SLOT_13_15));
        TransportGroup car = car(activity, payer, first, broken, last);

        settlementService.create(activity.getId(), car.getId(), settlementRequest(26000, true), payer.getId());
        finishSending();

        assertThat(sentTokens()).containsExactly("가부원-tok", "다부원-tok");
        assertThat(settlementRepository.count()).isOne();
        assertFailureLogIsClean("정산 요청 알림 전송 실패");
    }

    @Test
    @DisplayName("활동 마감: 한 명이 실패해도 나머지는 받고, 작업이 오류로 끝나지 않는다")
    void activityReminder() {
        Group group = group(DayOfWeek.WED, TimeSlot.SLOT_15_17);
        join(group, first, broken, last);
        Activity activity = activity(group);

        remindAt(14);

        assertThat(sentTokens()).containsExactly("가부원-tok", "다부원-tok");
        assertFailureLogIsClean("활동 마감 알림 전송 실패");
        assertThat(logs.list).anySatisfy(e ->
                assertThat(e.getFormattedMessage()).contains("activityId=" + activity.getId()));
    }

    /** 알림 전송 결과 줄만 */
    private List<String> results() {
        return logs.list.stream().map(ILoggingEvent::getFormattedMessage).filter(m -> m.startsWith("알림 전송:")).toList();
    }

    @Test
    @DisplayName("결과 로그는 알림 한 건에 한 줄이고 성공과 실패 수만 남는다. FCM 메시지 id, 오류 문구, 기기 토큰은 없다")
    void resultLog() {
        device(first, "가부원-둘째-tok");
        firebase.onSend = token -> {
            if (token.equals("나고장-tok")) {
                throw new java.io.IOException("거절된 토큰 " + token); // SDK가 이 문구를 자기 오류 문구에 담는다
            }
        };

        Long pollId = pollService.create(first.getId(), pollRequest("회식", true)).getId();
        finishSending();
        Group group = group(DayOfWeek.WED, TimeSlot.SLOT_15_17);
        join(group, first, broken, last);
        Activity activity = activity(group);
        remindAt(14);
        fcmService.sendToAll("제목", "본문");

        assertThat(results()).containsExactly(
                "알림 전송: 새 투표 알림 pollId=" + pollId + ", 성공 3, 실패 1 {UNKNOWN=1}",
                "알림 전송: 활동 마감 알림 activityId=" + activity.getId() + ", 성공 3, 실패 1 {UNKNOWN=1}",
                "알림 전송: 전체, 성공 3, 실패 1 {UNKNOWN=1}");
        assertThat(logs.list).allSatisfy(e -> {
            assertThat(e.getFormattedMessage()).doesNotContain("-tok", "messages/", "거절된");
            assertThat(e.getThrowableProxy()).isNull();
        });
    }

    @Test
    @DisplayName("예상하지 못한 오류도 실패로 세고, 모두 성공하면 실패 0으로 남는다")
    void resultLogCounts() {
        pollService.create(first.getId(), pollRequest("회식", true));
        finishSending();
        firebase.onSend = token -> { };
        fcmService.sendSettlementNotification(first.getId(), "제목", "본문", null);

        assertThat(results()).hasSize(2);
        assertThat(results().get(0)).endsWith("성공 2, 실패 1 {IllegalStateException=1}");
        assertThat(results().get(1)).isEqualTo("알림 전송: userId=" + first.getId() + ", 성공 1, 실패 0");
    }

    @Test
    @DisplayName("Firebase 요청마다 연결 5초, 응답 10초 제한이 실제로 걸리고, 시간 초과는 다시 보내지 않고 다음 사람으로 넘어간다")
    void timeout_isSetAndNotRetried() {
        firebase.onSend = token -> {
            if (token.equals("나고장-tok")) {
                throw new SocketTimeoutException("timeout");
            }
        };

        pollService.create(first.getId(), pollRequest("회식", true));
        finishSending();

        assertThat(firebase.timeouts).hasSize(3).containsOnly(List.of(5_000, 10_000)); // 세 명에게 한 번씩
        assertThat(sentTokens()).containsExactly("가부원-tok", "다부원-tok");
    }
}
