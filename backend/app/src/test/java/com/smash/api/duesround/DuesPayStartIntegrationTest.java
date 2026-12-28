package com.smash.api.duesround;

import com.smash.api.guarantee.GuaranteePeriodService;
import com.smash.common.exception.BusinessException;
import com.smash.domain.duesround.*;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;
import java.util.concurrent.*;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

/**
 * 납부 시작일 (진짜 DB, FcmService는 가짜).
 * 기본 예시: 2027-02-18에 등록, 활동 3/1~3/28, 납부 2/22~2/26
 */
class DuesPayStartIntegrationTest extends DuesTestBase {

    private static final LocalDate START = LocalDate.of(2027, 3, 1);
    private static final LocalDate END = LocalDate.of(2027, 3, 28);

    private Group mon;
    private User unpaid;
    private DuesReminderScheduler scheduler;

    @BeforeEach
    void members() {
        activateAllDays();
        mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        unpaid = tokened("미납");
        scheduler = new DuesReminderScheduler(pushService, clock);
        at(18, 12, 0);
    }

    private User tokened(String name) {
        User u = member(name, mon);
        token(u);
        return u;
    }

    private static LocalDate feb(int day) {
        return LocalDate.of(2027, 2, day);
    }

    private void at(int febDay, int hour, int minute) {
        clock.set(LocalDateTime.of(2027, 2, febDay, hour, minute));
    }

    private void nineOClock(int febDay) {
        at(febDay, 9, 0);
        scheduler.run();
    }

    private static DuesRoundRequest march(LocalDate payStart, LocalDate due) {
        DuesRoundRequest r = request("3월", START, END, due);
        r.setPayStartDate(payStart);
        return r;
    }

    private Long register() {
        return facade.create(march(feb(22), feb(26))).getId();
    }

    private void assertSent(int total) {
        verify(fcmService, times(total)).sendSettlementNotification(anyLong(), anyString(), anyString(), anyMap());
    }

    private void assertSentTo(User u, int count) {
        verify(fcmService, times(count)).sendSettlementNotification(eq(u.getId()), anyString(), anyString(), anyMap());
    }

    private String lastBody() {
        ArgumentCaptor<String> body = ArgumentCaptor.forClass(String.class);
        verify(fcmService, atLeastOnce()).sendSettlementNotification(anyLong(), anyString(), body.capture(), anyMap());
        return body.getValue();
    }

    private List<ReminderKind> kinds() {
        return logRepository.findAll().stream().map(DuesReminderLog::getKind).toList();
    }

    private static void assertCode(Throwable t, String code) {
        assertThat(t).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) t).getCode()).isEqualTo(code);
    }

    private void assertHidden(Long id) {
        assertThat(myDuesService.current(unpaid.getId())).isEmpty();
        assertThat(myDuesService.history(unpaid.getId())).isEmpty();
        assertCode(catchThrowable(() -> myDuesService.opened(unpaid.getId(), id)), "RESOURCE_NOT_FOUND");
        assertCode(catchThrowable(() -> myDuesService.confirm(unpaid.getId(), id)), "RESOURCE_NOT_FOUND");
        assertThat(payments()).isEmpty();
    }

    // ---------------------------------------------------------------- 예시 그대로

    @Test
    @DisplayName("예시: 2/18 등록 → 2/21까지 조용함 → 2/22 0시에 보임 → 09시 시작 알림 → 2/23 D-3 → 2/26 D-0")
    void example_dayByDay() {
        Long id = register();                       // 2/18
        assertHidden(id);
        assertThat(roundService.detail(id).isCollectionStarted()).isFalse();
        for (int day = 18; day <= 21; day++) {
            nineOClock(day);
            assertHidden(id);
        }
        clock.set(LocalDateTime.of(2027, 2, 21, 23, 59, 59));
        assertHidden(id);
        assertSent(0);
        assertThat(kinds()).isEmpty();

        at(22, 0, 0);
        var card = myDuesService.current(unpaid.getId());
        assertThat(card).hasSize(1);
        assertThat(card.get(0).getPayStartDate()).isEqualTo(feb(22));
        assertThat(myDuesService.history(unpaid.getId())).hasSize(1);
        assertThat(roundService.detail(id).isCollectionStarted()).isTrue();
        assertSent(0);                              // 보이지만 알림은 09시에

        nineOClock(22);
        assertSent(1);
        assertThat(lastBody()).contains("3월 회비는").contains("원이에요").contains("2월 26일");
        assertThat(kinds()).containsExactly(ReminderKind.START);

        nineOClock(23);
        assertSent(2);
        assertThat(lastBody()).contains("3일 남았어요");

        nineOClock(24);
        nineOClock(25);
        assertSent(2);

        nineOClock(26);
        assertSent(3);
        assertThat(lastBody()).contains("오늘이");
        assertThat(kinds()).containsExactly(ReminderKind.START, ReminderKind.AUTO_D3, ReminderKind.AUTO_D0);

        nineOClock(27);
        assertSent(3);
    }

    // ---------------------------------------------------------------- 만들기

    @Test
    @DisplayName("만들기: 옛 앱처럼 납부 시작일을 안 보내면 오늘이고, 커밋 직후 알림이 간다. 다음 09시에 다시 가지 않는다")
    void create_omitted_isToday() {
        var saved = facade.create(march(null, feb(26)));

        assertThat(saved.getPayStartDate()).isEqualTo(feb(18));
        assertThat(saved.isCollectionStarted()).isTrue();
        assertThat(roundRepository.findById(saved.getId()).orElseThrow().getPayStartDate()).isEqualTo(feb(18));
        assertSent(1);
        nineOClock(18);
        nineOClock(19);
        assertSent(1);
        assertThat(logRepository.findAll()).singleElement().satisfies(l -> {
            assertThat(l.getKind()).isEqualTo(ReminderKind.START);
            assertThat(l.getScopeKey()).isEqualTo("ALL");
            assertThat(l.getSentDate()).isEqualTo(feb(18));
            assertThat(l.getSentCount()).isEqualTo(1);
        });
    }

    @Test
    @DisplayName("만들기: 어제는 400, 오늘은 바로 알림, 내일은 저장만 되고 알림이 없다")
    void create_boundaries() {
        assertCode(catchThrowable(() -> facade.create(march(feb(17), feb(26)))), "INVALID_INPUT");
        assertThat(roundRepository.count()).isZero();

        var tomorrow = facade.create(march(feb(19), feb(26)));
        assertThat(tomorrow.isCollectionStarted()).isFalse();
        assertSent(0);
        assertThat(kinds()).isEmpty();
        roundService.delete(tomorrow.getId());

        facade.create(march(feb(18), feb(26)));
        assertSent(1);
    }

    @Test
    @DisplayName("시작일이 미래면 만들기와 수정이 발송을 부르지도 않는다")
    void facade_futureStart_doesNotCallPush() {
        DuesPushService push = mock(DuesPushService.class);
        DuesRoundFacade withMock = new DuesRoundFacade(roundService, push, clock);

        Long id = withMock.create(march(feb(22), feb(26))).getId();
        withMock.update(id, march(feb(23), feb(26)));
        verifyNoInteractions(push);

        withMock.update(id, march(feb(18), feb(26)));
        verify(push).requestRoundStarted(id, feb(18));
    }

    @Test
    @DisplayName("발송 쪽도 스스로 막는다: 시작 전이면 보내지 않고, 다른 날 다시 불러도 두 번 보내지 않는다")
    void notifyRoundStarted_guardsItself() {
        Long id = register();

        assertThat(pushService.notifyRoundStarted(id, feb(21))).isZero();
        assertThat(kinds()).isEmpty();
        assertThat(pushService.notifyRoundStarted(id, feb(22))).isEqualTo(1);
        assertThat(pushService.notifyRoundStarted(id, feb(23))).isZero();
        assertSent(1);
    }

    @Test
    @DisplayName("만들기: 납부 시작일은 기한과 같을 수 있고 늦으면 400. 활동 기간과의 앞뒤는 따지지 않는다")
    void create_payStartVersusDueAndPeriod() {
        assertCode(catchThrowable(() -> facade.create(march(feb(27), feb(26)))), "INVALID_INPUT");

        var same = facade.create(march(feb(26), feb(26)));
        roundService.delete(same.getId());
        // 활동이 끝난 뒤에 걷어도 된다
        var after = facade.create(march(LocalDate.of(2027, 4, 1), LocalDate.of(2027, 4, 5)));
        assertThat(after.getPayStartDate()).isEqualTo(LocalDate.of(2027, 4, 1));
    }

    // ---------------------------------------------------------------- 수정

    @Test
    @DisplayName("수정: 안 보내면 기존 값을 유지한다 (시작 전과 시작 뒤 모두)")
    void update_omitted_keeps() {
        Long id = register();

        assertThat(facade.update(id, march(null, feb(25))).getPayStartDate()).isEqualTo(feb(22));
        at(23, 12, 0);
        assertThat(facade.update(id, march(null, feb(26))).getPayStartDate()).isEqualTo(feb(22));
        assertSent(0);
    }

    @Test
    @DisplayName("수정: 시작 전에는 오늘 이후로 바꿀 수 있고 어제는 400. 미래로 바꾸면 알림이 없다")
    void update_beforeStart() {
        Long id = register();

        assertCode(catchThrowable(() -> facade.update(id, march(feb(17), feb(26)))), "INVALID_INPUT");
        assertThat(facade.update(id, march(feb(19), feb(26))).getPayStartDate()).isEqualTo(feb(19));
        assertSent(0);
        assertThat(roundRepository.findById(id).orElseThrow().getPayStartDate()).isEqualTo(feb(19));
    }

    @Test
    @DisplayName("수정: 오늘로 바꾸면 커밋 직후 미납자에게 한 번 알리고, 09시에 다시 보내지 않는다")
    void update_toToday_notifiesOnce() {
        Long id = register();
        User prepaid = tokened("미리냄");
        roundService.setPayment(id, prepaid.getId(), true, 1L);

        assertThat(facade.update(id, march(feb(18), feb(26))).isCollectionStarted()).isTrue();

        assertSentTo(unpaid, 1);
        assertSentTo(prepaid, 0);
        nineOClock(19);
        facade.update(id, march(feb(18), feb(26)));
        assertSent(1);
    }

    @Test
    @DisplayName("수정: 시작일 당일 0시~09시에 다른 것을 고쳐도(같은 시작일을 보내도) 알림은 09시에 간다")
    void update_onStartDayBeforeNine_doesNotNotifyEarly() {
        Long id = register();
        at(22, 0, 30);

        facade.update(id, march(feb(22), feb(26)));
        assertSent(0);

        nineOClock(22);
        assertSent(1);
    }

    @Test
    @DisplayName("수정: 납부가 시작된 뒤에는 같은 값만 통과하고 앞뒤 어느 쪽으로도 못 바꾼다")
    void update_afterStart_locked() {
        Long id = register();
        at(22, 0, 0);

        assertThat(facade.update(id, march(feb(22), feb(26))).getPayStartDate()).isEqualTo(feb(22));
        assertCode(catchThrowable(() -> facade.update(id, march(feb(21), feb(26)))), "INVALID_INPUT");
        assertCode(catchThrowable(() -> facade.update(id, march(feb(23), feb(26)))), "INVALID_INPUT");
        at(24, 12, 0);
        assertCode(catchThrowable(() -> facade.update(id, march(feb(24), feb(26)))), "INVALID_INPUT");
        assertThat(roundRepository.findById(id).orElseThrow().getPayStartDate()).isEqualTo(feb(22));
    }

    @Test
    @DisplayName("수정: 기한이 시작일보다 앞서게 되면 400 (기한만 당겨도, 시작일만 늦춰도). 같은 날은 된다")
    void update_dueBeforePayStart() {
        Long id = register();

        assertCode(catchThrowable(() -> facade.update(id, march(null, feb(21)))), "INVALID_INPUT");
        assertCode(catchThrowable(() -> facade.update(id, march(feb(27), feb(26)))), "INVALID_INPUT");
        assertThat(facade.update(id, march(null, feb(22))).getDueDate()).isEqualTo(feb(22));
    }

    @Test
    @DisplayName("수정: 활동 기간이 시작된 회차도 납부가 시작 전이면 시작일을 바꿀 수 있고, 기간 잠금은 그대로다")
    void update_activityStartedButNotCollecting() {
        Long id = facade.create(march(LocalDate.of(2027, 3, 10), LocalDate.of(2027, 3, 20))).getId();
        clock.set(LocalDate.of(2027, 3, 3));

        assertThat(facade.update(id, march(LocalDate.of(2027, 3, 12), LocalDate.of(2027, 3, 20))).getPayStartDate())
                .isEqualTo(LocalDate.of(2027, 3, 12));
        var moved = request("3월", START.plusDays(1), END, LocalDate.of(2027, 3, 20));
        assertCode(catchThrowable(() -> facade.update(id, moved)), "INVALID_INPUT");

        facade.update(id, march(LocalDate.of(2027, 3, 3), LocalDate.of(2027, 3, 20)));
        assertSent(1);
    }

    // ---------------------------------------------------------------- 시작 알림

    @Test
    @DisplayName("시작 알림: 09시를 놓치면 다음 실행 때 보내고, 그날 D-3와 겹치면 시작 알림만 간다")
    void start_missedNine_sentNextRun() {
        register();

        nineOClock(23); // 22일에는 서버가 꺼져 있었다. 23일은 D-3이기도 하다
        assertSent(1);
        assertThat(kinds()).containsExactly(ReminderKind.START);

        nineOClock(26);
        assertSent(2);
        assertThat(kinds()).containsExactly(ReminderKind.START, ReminderKind.AUTO_D0);
    }

    @Test
    @DisplayName("시작 알림: 기한 당일까지는 보내고(D-0 대신), 기한이 지났으면 보내지 않는다")
    void start_dueBoundary() {
        Long id = register();

        nineOClock(27);
        assertThat(pushService.notifyRoundStarted(id, feb(27))).isZero();
        assertSent(0);
        assertThat(kinds()).isEmpty();

        nineOClock(26);
        assertSent(1);
        assertThat(kinds()).containsExactly(ReminderKind.START);
    }

    @Test
    @DisplayName("시작 알림: 미납(NONE)에게만 간다. 미리 체크된 부원과 1차 부원은 빼고, 되돌린 부원은 받는다")
    void start_unpaidOnly() {
        Long id = register();
        User confirmed = tokened("이차");
        User opened = tokened("일차");
        User reverted = tokened("되돌림");
        roundService.setPayment(id, confirmed.getId(), true, 1L);
        roundService.setPayment(id, reverted.getId(), true, 1L);
        roundService.setPayment(id, reverted.getId(), false, 1L);
        at(22, 0, 5);
        myDuesService.opened(opened.getId(), id);

        nineOClock(22);

        assertSent(2);
        assertSentTo(unpaid, 1);
        assertSentTo(reverted, 1);
    }

    @Test
    @DisplayName("시작 알림: 같은 날 두 번 돌거나, 보내다 실패했어도 다시 보내지 않는다 (독촉과 같은 방식)")
    void start_once_evenWhenSendFails() {
        register();
        doThrow(new RuntimeException("fcm")).when(fcmService)
                .sendSettlementNotification(anyLong(), anyString(), anyString(), anyMap());

        nineOClock(22);
        nineOClock(22);
        nineOClock(24);

        assertSent(1);
        assertThat(logRepository.findAll()).singleElement().satisfies(l -> assertThat(l.getSentCount()).isZero());
    }

    @Test
    @DisplayName("시작 알림: 커밋 뒤 서버가 죽어 기록이 없으면 다음 09시가 보낸다")
    void start_crashAfterCommit_recovered() {
        roundService.create(march(feb(18), feb(26))); // 저장만 되고 알림 전에 죽은 상태

        nineOClock(19);

        assertSent(1);
    }

    @Test
    @DisplayName("시작 알림: 동시에 두 번 불러도 한 번만 간다")
    void start_concurrent() throws Exception {
        Long id = roundService.create(march(feb(18), feb(26))).getId();
        ExecutorService pool = Executors.newFixedThreadPool(2);
        try {
            CyclicBarrier barrier = new CyclicBarrier(2);
            Callable<Integer> call = () -> {
                barrier.await(5, TimeUnit.SECONDS);
                return pushService.notifyRoundStarted(id, feb(18));
            };
            Future<Integer> a = pool.submit(call);
            Future<Integer> b = pool.submit(call);
            assertThat(a.get(10, TimeUnit.SECONDS) + b.get(10, TimeUnit.SECONDS)).isEqualTo(1);
        } finally {
            pool.shutdownNow();
        }
        assertSent(1);
        assertThat(logRepository.count()).isEqualTo(1);
    }

    @Test
    @DisplayName("같은 날 겹침: 시작일이 기한 3일 전이거나 기한 당일이면 알림은 하루 한 번이고 문구에 기한이 있다")
    void sameDay_onlyStart() {
        Long d3 = facade.create(march(feb(23), feb(26))).getId();
        nineOClock(23);
        assertSent(1);
        assertThat(lastBody()).contains("납부 기한은 2월 26일");
        roundService.delete(d3);
        clearInvocations(fcmService);

        at(18, 12, 0);
        facade.create(march(feb(26), feb(26)));
        nineOClock(26);
        assertSent(1);
        assertThat(lastBody()).contains("납부 기한은 2월 26일");
        assertThat(kinds()).containsExactly(ReminderKind.START);
    }

    @Test
    @DisplayName("같은 날 겹침: 아침 일찍 만들어 바로 알린 회차에도 그날 09시 D-3를 보내지 않는다")
    void sameDay_createdBeforeNine() {
        at(18, 8, 0);
        facade.create(march(null, feb(21)));

        nineOClock(18); // 기한 2/21의 D-3

        assertSent(1);
        assertThat(kinds()).containsExactly(ReminderKind.START);
    }

    // ---------------------------------------------------------------- 시작 전에는 막힌다 / 허용된다

    @Test
    @DisplayName("독촉: 납부 시작 전에는 자동(D-3)도 수동(400)도 나가지 않고 기록도 없다. 시작 당일부터 된다")
    void reminders_blockedBeforeStart() {
        Long id = facade.create(march(feb(25), feb(26))).getId();

        nineOClock(23); // 기한 3일 전이지만 납부 시작 전
        assertCode(catchThrowable(() -> pushService.sendManualReminder(id, null, feb(24))), "INVALID_INPUT");
        assertCode(catchThrowable(() -> pushService.sendManualReminder(id, mon.getId(), feb(24))), "INVALID_INPUT");
        assertSent(0);
        assertThat(kinds()).isEmpty();

        assertThat(pushService.sendManualReminder(id, null, feb(25))).isEqualTo(1);
    }

    @Test
    @DisplayName("임원은 납부 시작 전에도 체크하고 되돌릴 수 있다. 그래도 부원에게는 시작 전까지 안 보인다")
    void adminCheck_allowedBeforeStart() {
        Long id = register();

        assertThat(roundService.setPayment(id, unpaid.getId(), true, 1L).getLevel()).isEqualTo(DuesLevel.CONFIRMED);
        assertThat(myDuesService.history(unpaid.getId())).isEmpty();
        assertThat(roundService.setPayment(id, unpaid.getId(), false, 1L).getLevel()).isEqualTo(DuesLevel.NONE);

        roundService.setPayment(id, unpaid.getId(), true, 1L);
        at(22, 0, 0);
        assertThat(myDuesService.history(unpaid.getId())).singleElement()
                .satisfies(h -> assertThat(h.getLevel()).isEqualTo(DuesLevel.CONFIRMED));
    }

    @Test
    @DisplayName("부원 목록: 시작 전 회차는 최대 2개 자리를 차지하지 않는다")
    void current_notStartedDoesNotTakeSlot() {
        rawRound("1월", LocalDate.of(2027, 1, 4), LocalDate.of(2027, 1, 29), LocalDate.of(2027, 1, 20), 1000);
        rawRound("2월", LocalDate.of(2027, 2, 1), feb(26), feb(20), 1000);
        register();

        assertThat(myDuesService.current(unpaid.getId())).extracting(MyDuesResponses.Current::getName)
                .containsExactly("2월", "1월");
    }

    // ---------------------------------------------------------------- 보장 기간, 응답

    @Test
    @DisplayName("보장 기간: 납부 시작 전이어도, 시작일을 바꿔도 활동 기간 그대로 쓴다")
    void guarantee_ignoresPayStart() {
        GuaranteePeriodService periods = new GuaranteePeriodService(roundRepository, clock);
        Long id = facade.create(march(LocalDate.of(2027, 3, 10), LocalDate.of(2027, 3, 20))).getId();

        var before = periods.periodFor(LocalDate.of(2027, 3, 2));
        assertThat(before.startDate()).isEqualTo(START);
        assertThat(before.endDate()).isEqualTo(END);
        facade.update(id, march(LocalDate.of(2027, 3, 15), LocalDate.of(2027, 3, 20)));
        assertThat(periods.periodFor(LocalDate.of(2027, 3, 2))).isEqualTo(before);
    }

    @Test
    @DisplayName("임원 응답: 목록, 상세, 만들기, 수정에 납부 시작일과 시작 여부가 있다")
    void adminResponses() {
        var created = facade.create(march(feb(22), feb(26)));
        var updated = facade.update(created.getId(), march(null, feb(26)));
        assertThat(List.of(created.getPayStartDate(), updated.getPayStartDate(),
                roundService.list().get(0).getPayStartDate(), roundService.detail(created.getId()).getPayStartDate()))
                .containsOnly(feb(22));
        assertThat(List.of(created.isCollectionStarted(), updated.isCollectionStarted(),
                roundService.list().get(0).isCollectionStarted())).containsOnly(false);

        at(22, 0, 0);
        assertThat(roundService.list().get(0).isCollectionStarted()).isTrue();
        assertThat(roundService.detail(created.getId()).isCollectionStarted()).isTrue();
    }

    // ---------------------------------------------------------------- 옛 서버가 만든 회차 (칸이 NULL)

    @Test
    @DisplayName("칸이 비어 있는 회차: 시작된 것으로 보고, 시작 알림은 다시 보내지 않으며, 독촉은 그대로 간다")
    void legacyNull() {
        DuesRound old = rawRound("옛 회차", START, END, feb(26), 13000);

        assertThat(myDuesService.current(unpaid.getId())).hasSize(1);
        assertThat(myDuesService.current(unpaid.getId()).get(0).getPayStartDate()).isNotNull();
        nineOClock(22);
        assertSent(0);
        nineOClock(23);
        assertSent(1);
        assertThat(kinds()).containsExactly(ReminderKind.AUTO_D3);
        assertCode(catchThrowable(() -> facade.update(old.getId(), march(feb(25), feb(26)))), "INVALID_INPUT");
    }

    // ---------------------------------------------------------------- 쿼리 수

    private long queries(Runnable call) {
        Statistics stats = emf.unwrap(SessionFactory.class).getStatistics();
        em.clear();
        stats.clear();
        call.run();
        return stats.getPrepareStatementCount();
    }

    @Test
    @DisplayName("쿼리 수: 부원 화면과 임원 화면이 늘지 않는다 (current 6, history 5, 목록 2, 상세 6)")
    void queryCounts() {
        Long id = register();
        at(22, 12, 0);

        assertThat(queries(() -> myDuesService.current(unpaid.getId()))).isEqualTo(6);
        assertThat(queries(() -> myDuesService.history(unpaid.getId()))).isEqualTo(5);
        assertThat(queries(roundService::list)).isEqualTo(2);
        assertThat(queries(() -> roundService.detail(id))).isEqualTo(6); // 구분 이름용 이름 조회 1번 포함
    }

    @Test
    @DisplayName("대상이 아닌 부원(조 없음, 대기)은 시작 뒤에도 받지 않는다")
    void start_notTargets() {
        User noGroup = user("조없음", Status.ACTIVE, Role.MEMBER, null);
        User pending = user("대기", Status.PENDING, Role.MEMBER, mon);
        token(noGroup);
        token(pending);
        register();

        nineOClock(22);

        assertSent(1);
        assertSentTo(unpaid, 1);
    }
}
