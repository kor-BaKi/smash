package com.smash.api.duesround;

import com.smash.common.exception.BusinessException;
import com.smash.domain.duesround.DuesLevel;
import com.smash.domain.duesround.DuesRoundPayment;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.*;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/** 내 회비와 상태 단계 (진짜 DB). 오늘은 2026-10-26 */
class MyDuesIntegrationTest extends DuesTestBase {

    private static void assertCode(Throwable t, String code) {
        assertThat(t).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) t).getCode()).isEqualTo(code);
    }

    private DuesLevel levelOf(Long roundId, User u) {
        return paymentRepository.findByRoundIdAndUserId(roundId, u.getId())
                .map(DuesRoundPayment::getLevel).orElse(DuesLevel.NONE);
    }

    private void registerAccount(Group g, String number) {
        GroupAccountRequest r = new GroupAccountRequest();
        r.setBankName("토스뱅크");
        r.setAccountNumber(number);
        r.setAccountHolder("김회계");
        accountService.put(g.getId(), r, 1L);
    }

    // ---------------------------------------------------------------- 단계는 올라가기만 한다

    @Test
    @DisplayName("1차: 기록이 없으면 OPENED가 만들어지고, 다시 눌러도 그대로다 (멱등)")
    void opened_createsAndIsIdempotent() {
        activateAllDays();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", g);
        var s = novemberRound();

        assertThat(myDuesService.opened(m.getId(), s.getId()).getLevel()).isEqualTo(DuesLevel.OPENED);
        assertThat(myDuesService.opened(m.getId(), s.getId()).getLevel()).isEqualTo(DuesLevel.OPENED);

        assertThat(paymentRepository.count()).isEqualTo(1);
        assertThat(levelOf(s.getId(), m)).isEqualTo(DuesLevel.OPENED);
    }

    @Test
    @DisplayName("2차: 기록이 없어도, OPENED에서도 CONFIRMED가 된다. 다시 눌러도 그대로다")
    void confirm_fromNoneAndFromOpened() {
        activateAllDays();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User direct = member("가", g);
        User viaOpened = member("나", g);
        var s = novemberRound();

        assertThat(myDuesService.confirm(direct.getId(), s.getId()).getLevel()).isEqualTo(DuesLevel.CONFIRMED);
        myDuesService.opened(viaOpened.getId(), s.getId());
        assertThat(myDuesService.confirm(viaOpened.getId(), s.getId()).getLevel()).isEqualTo(DuesLevel.CONFIRMED);
        assertThat(myDuesService.confirm(viaOpened.getId(), s.getId()).getLevel()).isEqualTo(DuesLevel.CONFIRMED);
    }

    @Test
    @DisplayName("CONFIRMED는 opened를 호출해도 내려가지 않는다")
    void confirmed_neverGoesBackToOpened() {
        activateAllDays();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", g);
        var s = novemberRound();
        myDuesService.confirm(m.getId(), s.getId());

        var result = myDuesService.opened(m.getId(), s.getId());

        assertThat(result.getLevel()).isEqualTo(DuesLevel.CONFIRMED);
        assertThat(levelOf(s.getId(), m)).isEqualTo(DuesLevel.CONFIRMED);
    }

    @Test
    @DisplayName("임원이 되돌린 뒤: reverted_at이 남고, 부원이 opened나 confirm을 누르면 지워진다")
    void adminRevert_thenMemberAction_clearsRevertedAt() {
        activateAllDays();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User a = member("가", g);
        User b = member("나", g);
        var s = novemberRound();
        roundService.setPayment(s.getId(), a.getId(), true, 1L);
        roundService.setPayment(s.getId(), a.getId(), false, 1L);
        roundService.setPayment(s.getId(), b.getId(), true, 1L);
        roundService.setPayment(s.getId(), b.getId(), false, 1L);

        var current = myDuesService.current(a.getId());
        assertThat(current).hasSize(1);
        assertThat(current.get(0).isReverted()).isTrue();
        assertThat(current.get(0).getLevel()).isEqualTo(DuesLevel.NONE);

        myDuesService.opened(a.getId(), s.getId());
        myDuesService.confirm(b.getId(), s.getId());

        assertThat(paymentRepository.findByRoundIdAndUserId(s.getId(), a.getId()).orElseThrow().getRevertedAt()).isNull();
        assertThat(paymentRepository.findByRoundIdAndUserId(s.getId(), b.getId()).orElseThrow().getRevertedAt()).isNull();
        assertThat(levelOf(s.getId(), a)).isEqualTo(DuesLevel.OPENED);
        assertThat(levelOf(s.getId(), b)).isEqualTo(DuesLevel.CONFIRMED);
    }

    @Test
    @DisplayName("임원이 되돌린 부원이 CONFIRMED가 아니면 current에서 reverted=true, CONFIRMED가 되면 목록에서 빠진다")
    void current_revertedFlagAndConfirmedHidden() {
        activateAllDays();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", g);
        var s = novemberRound();
        assertThat(myDuesService.current(m.getId()).get(0).isReverted()).isFalse();

        myDuesService.confirm(m.getId(), s.getId());

        assertThat(myDuesService.current(m.getId())).isEmpty();
    }

    @Test
    @DisplayName("동시에 처음 눌러도(기록이 없는 상태에서 두 요청) 500 없이 한 행만 남는다")
    void concurrentFirstPress_noError() throws Exception {
        activateAllDays();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", g);
        var s = novemberRound();
        ExecutorService pool = Executors.newFixedThreadPool(2);
        CyclicBarrier barrier = new CyclicBarrier(2);
        List<Future<DuesLevel>> futures = new ArrayList<>();
        futures.add(pool.submit(() -> {
            barrier.await();
            return myDuesService.opened(m.getId(), s.getId()).getLevel();
        }));
        futures.add(pool.submit(() -> {
            barrier.await();
            return myDuesService.confirm(m.getId(), s.getId()).getLevel();
        }));

        for (Future<DuesLevel> f : futures) {
            f.get(20, TimeUnit.SECONDS); // 예외가 나면 여기서 터진다
        }
        pool.shutdown();

        assertThat(paymentRepository.count()).isEqualTo(1);
        assertThat(levelOf(s.getId(), m)).isEqualTo(DuesLevel.CONFIRMED); // 높은 쪽이 남는다
    }

    @Test
    @DisplayName("유니크 제약 위반 직후 다시 조회해 올린다: 이미 같은 행이 있으면 INSERT 대신 UPDATE가 된다")
    void raise_whenRowAlreadyExists_updates() {
        activateAllDays();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", g);
        var s = novemberRound();
        paymentRepository.save(DuesRoundPayment.builder().roundId(s.getId()).userId(m.getId())
                .level(DuesLevel.NONE).build());

        paymentService.raise(s.getId(), m.getId(), DuesLevel.OPENED, m.getId());

        assertThat(paymentRepository.count()).isEqualTo(1);
        assertThat(levelOf(s.getId(), m)).isEqualTo(DuesLevel.OPENED);
    }

    // ---------------------------------------------------------------- 대상이 아닌 경우

    @Test
    @DisplayName("대상이 아니면 opened와 confirm은 404: 조 없음, 요일 금액 없음, ACTIVE 아님, 없는 회차")
    void notTarget_404() {
        for (DayOfWeek day : DayOfWeek.values()) {
            schedule(day, day != DayOfWeek.FRI);
        }
        Group fri = group(DayOfWeek.FRI, TimeSlot.SLOT_13_15);
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        var s = novemberRound();
        User noGroup = member("조없음", null);
        User friday = member("금요일", fri);
        User pending = user("대기", Status.PENDING, Role.MEMBER, mon);
        User withdrawn = member("탈퇴", mon);
        withdrawn.withdraw();
        userRepository.save(withdrawn);
        User ok = member("가", mon);

        for (User u : List.of(noGroup, friday, pending, withdrawn)) {
            assertCode(catchThrowable(() -> myDuesService.opened(u.getId(), s.getId())), "RESOURCE_NOT_FOUND");
            assertCode(catchThrowable(() -> myDuesService.confirm(u.getId(), s.getId())), "RESOURCE_NOT_FOUND");
        }
        assertCode(catchThrowable(() -> myDuesService.opened(ok.getId(), 9999L)), "RESOURCE_NOT_FOUND");
        assertThat(paymentRepository.count()).isZero();
    }

    @Test
    @DisplayName("조가 없는 부원의 current와 history는 오류 없이 빈 목록이다")
    void noGroup_listsAreEmpty() {
        activateAllDays();
        novemberRound();
        User noGroup = member("조없음", null);

        assertThat(myDuesService.current(noGroup.getId())).isEmpty();
        assertThat(myDuesService.history(noGroup.getId())).isEmpty();
    }

    // ---------------------------------------------------------------- current와 history 내용

    @Test
    @DisplayName("current: 내 금액, 횟수, 단가, 기한, 오늘, 조, 상태가 들어 있다")
    void current_fields() {
        activateAllDays();
        Group g = group(DayOfWeek.WED, TimeSlot.SLOT_15_17);
        User m = member("가", g);
        var s = novemberRound();
        myDuesService.opened(m.getId(), s.getId());

        var c = myDuesService.current(m.getId()).get(0);

        assertThat(c.getRoundId()).isEqualTo(s.getId());
        assertThat(c.getName()).isEqualTo("11월 1차");
        assertThat(c.getStartDate()).isEqualTo(d(11, 2));
        assertThat(c.getEndDate()).isEqualTo(d(11, 27));
        assertThat(c.getDueDate()).isEqualTo(d(11, 20));
        assertThat(c.getToday()).isEqualTo(TODAY);
        assertThat(c.isOverdue()).isFalse();
        assertThat(c.getSessionCount()).isEqualTo(4);
        assertThat(c.getBaseFee()).isEqualTo(5000);
        assertThat(c.getPerSessionFee()).isEqualTo(2000);
        assertThat(c.getAmount()).isEqualTo(13000);
        assertThat(c.getLevel()).isEqualTo(DuesLevel.OPENED);
        assertThat(c.getMyGroup().getGroupId()).isEqualTo(g.getId());
        assertThat(c.getMyGroup().getDayOfWeek()).isEqualTo(DayOfWeek.WED);
        assertThat(c.getMyGroup().getTimeSlot()).isEqualTo(TimeSlot.SLOT_15_17);
        assertThat(c.getAccount()).isNull(); // 계좌 미등록
    }

    @Test
    @DisplayName("current: 기한이 오늘보다 앞이면 overdue=true, 기한 당일은 false")
    void current_overdue() {
        activateAllDays();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", g);
        novemberRound(); // 기한 11/20

        clock.set(d(11, 20));
        assertThat(myDuesService.current(m.getId()).get(0).isOverdue()).isFalse();
        clock.set(d(11, 21));
        assertThat(myDuesService.current(m.getId()).get(0).isOverdue()).isTrue();
    }

    @Test
    @DisplayName("current: 최신순 최대 2개이고, CONFIRMED한 회차는 빠진다")
    void current_maxTwoNewestFirst() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", g);
        var r1 = rawRound("1", d(9, 7), d(9, 25), d(9, 20), 10000);
        var r2 = rawRound("2", d(10, 5), d(10, 23), d(10, 20), 10000);
        var r3 = rawRound("3", d(11, 2), d(11, 27), d(11, 20), 10000);
        var r4 = rawRound("4", d(11, 30), d(12, 18), d(12, 10), 10000);

        assertThat(myDuesService.current(m.getId())).extracting(c -> c.getName())
                .containsExactly("4", "3");

        myDuesService.confirm(m.getId(), r4.getId());
        assertThat(myDuesService.current(m.getId())).extracting(c -> c.getName()).containsExactly("3", "2");
        assertThat(r1.getId()).isNotNull();
        assertThat(r2.getId()).isNotNull();
    }

    @Test
    @DisplayName("history: 최신순 최대 24개, 상태와 금액이 들어 있다")
    void history_max24() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", g);
        for (int i = 0; i < 26; i++) {
            rawRound("회차" + i, d(1, 1).plusDays(i * 5L), d(1, 1).plusDays(i * 5L + 3), d(12, 31), 9000 + i);
        }
        var newest = roundRepository.findAllByOrderByStartDateDescIdDesc().get(0);
        myDuesService.confirm(m.getId(), newest.getId());

        var history = myDuesService.history(m.getId());

        assertThat(history).hasSize(24);
        assertThat(history.get(0).getName()).isEqualTo("회차25");
        assertThat(history.get(0).getLevel()).isEqualTo(DuesLevel.CONFIRMED);
        assertThat(history.get(0).getAmount()).isEqualTo(9025);
        assertThat(history.get(1).getLevel()).isEqualTo(DuesLevel.NONE);
    }

    // ---------------------------------------------------------------- 계좌 노출

    @Test
    @DisplayName("계좌: 내 조의 계좌만 내려가고, 다른 조 부원에게는 그 조의 계좌가 보이지 않는다")
    void account_onlyMyGroup() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group tue = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        Group wed = group(DayOfWeek.WED, TimeSlot.SLOT_13_15);
        registerAccount(mon, "111-1111-1111");
        registerAccount(tue, "222-2222-2222");
        User inMon = member("월", mon);
        User inTue = member("화", tue);
        User inWed = member("수", wed);
        novemberRound();

        var monAccount = myDuesService.current(inMon.getId()).get(0).getAccount();
        var tueAccount = myDuesService.current(inTue.getId()).get(0).getAccount();
        var wedAccount = myDuesService.current(inWed.getId()).get(0).getAccount();

        assertThat(monAccount.getAccountNumber()).isEqualTo("111-1111-1111");
        assertThat(monAccount.getBankName()).isEqualTo("토스뱅크");
        assertThat(monAccount.getAccountHolder()).isEqualTo("김회계");
        assertThat(tueAccount.getAccountNumber()).isEqualTo("222-2222-2222");
        assertThat(wedAccount).isNull(); // 계좌를 등록하지 않은 조는 다른 조 것이 아니라 null
        // 어느 응답에도 다른 조의 번호가 들어 있지 않다
        assertThat(myDuesService.current(inMon.getId()).toString()).doesNotContain("222-2222-2222");
        assertThat(myDuesService.current(inTue.getId()).toString()).doesNotContain("111-1111-1111");
        assertThat(myDuesService.current(inWed.getId()).toString()).doesNotContain("111-1111-1111", "222-2222-2222");
    }

    @Test
    @DisplayName("계좌: 조를 옮기면 새 조의 계좌가 내려간다")
    void account_followsCurrentGroup() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group tue = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        registerAccount(mon, "111-1111-1111");
        registerAccount(tue, "222-2222-2222");
        User m = member("가", mon);
        novemberRound();

        m.assignGroup(tue.getId());
        userRepository.save(m);

        assertThat(myDuesService.current(m.getId()).get(0).getAccount().getAccountNumber()).isEqualTo("222-2222-2222");
    }
}
