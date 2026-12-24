package com.smash.api.duesround;

import com.smash.common.exception.BusinessException;
import com.smash.domain.duesround.DuesLevel;
import com.smash.domain.duesround.DuesReminderLog;
import com.smash.domain.duesround.ReminderKind;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.User;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

/** 회비 푸시 (진짜 DB, FcmService는 가짜). 오늘은 2026-10-26 */
class DuesPushIntegrationTest extends DuesTestBase {

    private static final String SETTLEMENT_TYPE_CHECK = "DUES";

    private void verifySentOnlyTo(User... users) {
        for (User u : users) {
            verify(fcmService).sendSettlementNotification(eq(u.getId()), anyString(), anyString(), anyMap());
        }
        verify(fcmService, times(users.length)).sendSettlementNotification(anyLong(), anyString(), anyString(), anyMap());
    }

    /** 두 조(월, 화), 월 조 3명과 화 조 1명, 모두 토큰이 있다. 회차는 11/2~11/27 (기한 11/20) */
    private record Setup(DuesRoundResponses.Summary round, Group mon, Group tue,
                         User none, User opened, User confirmed, User tueNone) {
    }

    private Setup setup() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group tue = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        User none = member("미납", mon);
        User opened = member("일차", mon);
        User confirmed = member("이차", mon);
        User tueNone = member("화미납", tue);
        for (User u : new User[]{none, opened, confirmed, tueNone}) {
            token(u);
        }
        var round = facade.create(request("11월 1차", d(11, 2), d(11, 27), d(11, 20))); // 오늘부터 걷는다 (시작 알림도 나간다)
        paymentService.raise(round.getId(), opened.getId(), DuesLevel.OPENED, opened.getId());
        paymentService.raise(round.getId(), confirmed.getId(), DuesLevel.CONFIRMED, confirmed.getId());
        assertThat(reminderLogs()).isEmpty();
        clearInvocations(fcmService);
        return new Setup(round, mon, tue, none, opened, confirmed, tueNone);
    }

    /** 시작 알림 기록을 뺀 독촉 기록 */
    private List<DuesReminderLog> reminderLogs() {
        return logRepository.findAll().stream().filter(l -> l.getKind() != ReminderKind.START).toList();
    }

    // ---------------------------------------------------------------- 회차 시작 푸시

    @Test
    @DisplayName("회차 시작: 미납 부원에게 그 부원의 금액과 기한을 보낸다 (이름은 없다)")
    void roundStarted_unpaidTargets() {
        Setup s = setup();
        logRepository.deleteAll(); // 아직 알리지 않은 상태로

        int sent = pushService.notifyRoundStarted(s.round().getId(), TODAY);

        assertThat(sent).isEqualTo(2); // 1차와 2차는 뺀다
        ArgumentCaptor<String> title = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<String> body = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<Map<String, String>> data = ArgumentCaptor.forClass(Map.class);
        verifySentOnlyTo(s.none(), s.tueNone());
        verify(fcmService, times(2)).sendSettlementNotification(anyLong(), title.capture(), body.capture(), data.capture());
        assertThat(title.getAllValues()).containsOnly("회비 안내");
        assertThat(body.getAllValues()).allSatisfy(b -> {
            assertThat(b).contains("13,000원").contains("11월 20일");
            assertThat(b).doesNotContain("미납", "일차", "이차", "화미납"); // 이름이 없다
        });
        assertThat(data.getAllValues()).allSatisfy(m -> {
            assertThat(m.get("type")).isEqualTo(SETTLEMENT_TYPE_CHECK);
            assertThat(m.get("roundId")).isEqualTo(String.valueOf(s.round().getId()));
        });
    }

    @Test
    @DisplayName("회차 시작: 토큰이 없는 사용자는 건너뛰고 세지 않는다")
    void roundStarted_skipsUsersWithoutToken() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User withToken = member("가", mon);
        member("토큰없음", mon);
        token(withToken);
        var round = novemberRound();

        int sent = pushService.notifyRoundStarted(round.getId(), TODAY);

        assertThat(sent).isEqualTo(1);
        verifySentOnlyTo(withToken);
    }

    @Test
    @DisplayName("회차 시작: 한 사람의 전송 실패가 나머지를 막지 않는다")
    void roundStarted_oneFailureDoesNotStopOthers() {
        Setup s = setup();
        logRepository.deleteAll();
        doThrow(new RuntimeException("fcm down")).when(fcmService)
                .sendSettlementNotification(eq(s.none().getId()), anyString(), anyString(), anyMap());

        int sent = pushService.notifyRoundStarted(s.round().getId(), TODAY);

        assertThat(sent).isEqualTo(1);
        verify(fcmService).sendSettlementNotification(eq(s.tueNone().getId()), anyString(), anyString(), anyMap());
    }

    @Test
    @DisplayName("저장과 푸시는 분리된다: 시작 푸시가 터져도 회차는 저장되고 응답이 간다")
    void facade_pushFailureKeepsSave() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        token(member("가", mon));
        doThrow(new RuntimeException("boom")).when(fcmService)
                .sendSettlementNotification(anyLong(), anyString(), anyString(), anyMap());
        DuesPushService exploding = mock(DuesPushService.class);
        doThrow(new RuntimeException("push exploded")).when(exploding).requestRoundStarted(anyLong(), any());
        DuesRoundFacade facade = new DuesRoundFacade(roundService, exploding, clock);

        var saved = facade.create(request("11월", d(11, 2), d(11, 27), d(11, 20)));

        assertThat(saved.getId()).isNotNull();
        assertThat(roundRepository.findById(saved.getId())).isPresent();
        assertThat(amountRepository.findByRoundId(saved.getId())).hasSize(5);
        verify(exploding).requestRoundStarted(saved.getId(), TODAY);
    }

    @Test
    @DisplayName("저장이 실패하면(검증 오류) 푸시는 보내지 않는다")
    void facade_noPushWhenSaveFails() {
        activateAllDays();
        DuesPushService spy = mock(DuesPushService.class);
        DuesRoundFacade facade = new DuesRoundFacade(roundService, spy, clock);

        assertThat(catchThrowable(() -> facade.create(request("x", d(11, 27), d(11, 2), d(11, 20)))))
                .isInstanceOf(BusinessException.class);

        verifyNoInteractions(spy);
    }

    // ---------------------------------------------------------------- 수동 독촉

    @Test
    @DisplayName("수동 독촉: 미납자(기록 없음)에게만 간다 (1차와 2차는 제외)")
    void manual_unpaidOnly() {
        Setup s = setup();

        int sent = pushService.sendManualReminder(s.round().getId(), null, TODAY);

        assertThat(sent).isEqualTo(2); // 미납, 화미납
        verifySentOnlyTo(s.none(), s.tueNone());
    }

    @Test
    @DisplayName("수동 독촉: 임원이 되돌린(NONE) 부원은 다시 미납으로 취급해 보낸다")
    void manual_revertedCountsAsUnpaid() {
        Setup s = setup();
        roundService.setPayment(s.round().getId(), s.confirmed().getId(), false, 1L);

        pushService.sendManualReminder(s.round().getId(), null, TODAY);

        verify(fcmService).sendSettlementNotification(eq(s.confirmed().getId()), anyString(), anyString(), anyMap());
    }

    @Test
    @DisplayName("수동 독촉: 조를 지정하면 그 조의 미납자에게만 간다")
    void manual_groupScope() {
        Setup s = setup();

        int sent = pushService.sendManualReminder(s.round().getId(), s.tue().getId(), TODAY);

        assertThat(sent).isEqualTo(1);
        verifySentOnlyTo(s.tueNone());
    }

    @Test
    @DisplayName("수동 독촉: 같은 회차, 같은 범위는 하루에 한 번 (두 번째는 409 REMINDER_ALREADY_SENT), 다른 범위나 다음 날은 가능")
    void manual_oncePerScopePerDay() {
        Setup s = setup();
        pushService.sendManualReminder(s.round().getId(), null, TODAY);
        clearInvocations(fcmService);

        Throwable again = catchThrowable(() -> pushService.sendManualReminder(s.round().getId(), null, TODAY));
        assertThat(again).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) again).getCode()).isEqualTo("REMINDER_ALREADY_SENT");
        verifyNoInteractions(fcmService);

        // 다른 범위(조)는 따로 센다
        assertThat(pushService.sendManualReminder(s.round().getId(), s.mon().getId(), TODAY)).isEqualTo(1);
        // 다음 날은 다시 가능
        assertThat(pushService.sendManualReminder(s.round().getId(), null, TODAY.plusDays(1))).isEqualTo(2);
        assertThat(reminderLogs()).hasSize(3);
    }

    @Test
    @DisplayName("수동 독촉: 없는 회차와 이 회차에 없는 조는 404이고 기록을 남기지 않는다")
    void manual_notFound() {
        Setup s = setup();
        Group fridayGroup = group(DayOfWeek.FRI, TimeSlot.SLOT_13_15);

        assertThat(((BusinessException) catchThrowable(() -> pushService.sendManualReminder(999L, null, TODAY))).getCode())
                .isEqualTo("RESOURCE_NOT_FOUND");
        assertThat(((BusinessException) catchThrowable(
                () -> pushService.sendManualReminder(s.round().getId(), 98765L, TODAY))).getCode())
                .isEqualTo("RESOURCE_NOT_FOUND");
        assertThat(fridayGroup.getId()).isNotNull();
        assertThat(reminderLogs()).isEmpty();
    }

    @Test
    @DisplayName("수동 독촉: 보낸 인원이 로그에 남는다")
    void manual_logsSentCount() {
        Setup s = setup();

        pushService.sendManualReminder(s.round().getId(), null, TODAY);

        var log = reminderLogs().get(0);
        assertThat(log.getKind()).isEqualTo(ReminderKind.MANUAL);
        assertThat(log.getScopeKey()).isEqualTo("ALL");
        assertThat(log.getSentCount()).isEqualTo(2);
        assertThat(log.getSentDate()).isEqualTo(TODAY);
    }

    // ---------------------------------------------------------------- 자동 독촉

    @Test
    @DisplayName("자동 D-3: 기한 3일 전 아침에 미납자에게만 간다 (OPENED와 CONFIRMED 제외)")
    void autoD3_unpaidOnly() {
        Setup s = setup(); // 기한 11/20

        pushService.runDaily(d(11, 17));

        verifySentOnlyTo(s.none(), s.tueNone());
        assertThat(reminderLogs()).singleElement()
                .satisfies(l -> assertThat(l.getKind()).isEqualTo(ReminderKind.AUTO_D3));
    }

    @Test
    @DisplayName("자동 D-0: 기한 당일 아침에 미납자에게만 간다")
    void autoD0_unpaidOnly() {
        Setup s = setup();

        pushService.runDaily(d(11, 20));

        verifySentOnlyTo(s.none(), s.tueNone());
        assertThat(reminderLogs()).singleElement()
                .satisfies(l -> assertThat(l.getKind()).isEqualTo(ReminderKind.AUTO_D0));
    }

    @Test
    @DisplayName("자동: 기한과 상관없는 날에는 아무것도 보내지 않는다")
    void auto_otherDays_nothing() {
        setup();

        pushService.runDaily(d(11, 18));
        pushService.runDaily(d(11, 21));

        verifyNoInteractions(fcmService);
        assertThat(reminderLogs()).isEmpty();
    }

    @Test
    @DisplayName("자동: 같은 날 두 번 돌려도(재시작, 중복 실행) 한 번만 간다")
    void auto_dedupe() {
        Setup s = setup();

        pushService.runDaily(d(11, 17));
        pushService.runDaily(d(11, 17));

        verifySentOnlyTo(s.none(), s.tueNone());
        assertThat(reminderLogs()).hasSize(1);
    }

    @Test
    @DisplayName("자동: 기한 D-3 이후 D-0에 다시 한 번 간다 (종류가 다르면 따로 센다)")
    void auto_d3ThenD0() {
        Setup s = setup();

        pushService.runDaily(d(11, 17));
        pushService.runDaily(d(11, 20));

        verify(fcmService, times(2)).sendSettlementNotification(eq(s.none().getId()), anyString(), anyString(), anyMap());
        assertThat(reminderLogs()).hasSize(2);
    }

    @Test
    @DisplayName("자동: 수동 독촉을 보낸 날에도 자동 독촉은 따로 간다")
    void auto_independentOfManual() {
        Setup s = setup();
        pushService.sendManualReminder(s.round().getId(), null, d(11, 17));
        clearInvocations(fcmService);

        pushService.runDaily(d(11, 17));

        verifySentOnlyTo(s.none(), s.tueNone());
    }

    @Test
    @DisplayName("자동: 푸시를 못 보낸 사용자가 있어도 로그에는 보낸 수만 남고 나머지는 계속 간다")
    void auto_failureDoesNotStopOthers() {
        Setup s = setup();
        doThrow(new RuntimeException("fcm")).when(fcmService)
                .sendSettlementNotification(eq(s.none().getId()), anyString(), anyString(), anyMap());

        pushService.runDaily(d(11, 17));

        verify(fcmService).sendSettlementNotification(eq(s.tueNone().getId()), anyString(), anyString(), anyMap());
        assertThat(reminderLogs().get(0).getSentCount()).isEqualTo(1);
    }

    // ---------------------------------------------------------------- 개강 알림

    @Test
    @DisplayName("개강 7일 전: 조가 없는 활동 부원 수를 모든 임원에게 알린다 (활동 알림 설정을 따른다)")
    void semesterAlert_sendsToAdmins() {
        semester(d(3, 2), d(6, 19));
        semester(d(9, 1), d(12, 18));
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User a1 = admin("임원1");
        User a2 = admin("임원2");
        admin("토큰없는임원");
        token(a1);
        token(a2);
        member("배정됨", g);
        member("미배정1", null);
        member("미배정2", null);
        user("대기", com.smash.domain.user.Status.PENDING, com.smash.domain.user.Role.MEMBER, null);

        pushService.runDaily(d(8, 25)); // 9/1의 7일 전

        ArgumentCaptor<String> body = ArgumentCaptor.forClass(String.class);
        verify(fcmService).sendActivityNotificationToUser(eq(a1.getId()), anyString(), body.capture(), anyMap());
        verify(fcmService).sendActivityNotificationToUser(eq(a2.getId()), anyString(), anyString(), anyMap());
        verify(fcmService, times(2)).sendActivityNotificationToUser(anyLong(), anyString(), anyString(), anyMap());
        assertThat(body.getValue()).isEqualTo("개강이 7일 남았는데 아직 조에 배정되지 않은 부원이 5명이에요."); // 미배정 부원 2명 + 조가 없는 임원 3명 (기존 미배정 목록과 같은 기준)
    }

    @Test
    @DisplayName("개강 7일 전이어도 미배정 부원이 0명이면 보내지 않는다")
    void semesterAlert_noneUnassigned_noPush() {
        semester(d(9, 1), d(12, 18));
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User adminInGroup = user("임원", com.smash.domain.user.Status.ACTIVE, com.smash.domain.user.Role.ADMIN, g);
        token(adminInGroup);
        member("배정됨", g);

        pushService.runDaily(d(8, 25));

        verify(fcmService, never()).sendActivityNotificationToUser(anyLong(), anyString(), anyString(), anyMap());
    }

    @Test
    @DisplayName("개강 알림: 시작일이 7일 뒤가 아닌 날(6일 전, 8일 전)에는 보내지 않는다")
    void semesterAlert_onlyExactlySevenDays() {
        semester(d(9, 1), d(12, 18));
        token(admin("임원"));
        member("미배정", null);

        pushService.runDaily(d(8, 24));
        pushService.runDaily(d(8, 26));

        verify(fcmService, never()).sendActivityNotificationToUser(anyLong(), anyString(), anyString(), anyMap());
    }

    @Test
    @DisplayName("학기가 없으면 개강 알림도 없다")
    void semesterAlert_noSemester() {
        token(admin("임원"));
        member("미배정", null);

        pushService.runDaily(d(8, 25));

        verifyNoInteractions(fcmService);
    }
}
