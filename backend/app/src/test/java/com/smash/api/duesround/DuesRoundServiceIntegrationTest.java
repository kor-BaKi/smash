package com.smash.api.duesround;

import com.smash.common.exception.BusinessException;
import com.smash.domain.duesround.DuesLevel;
import com.smash.domain.duesround.DuesRound;
import com.smash.domain.duesround.DuesRoundAmount;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/** 회차 저장, 수정, 삭제, 미리보기, 상세 (진짜 DB). 오늘은 2026-10-26(월) */
class DuesRoundServiceIntegrationTest extends DuesTestBase {

    private static void assertCode(Throwable t, String code) {
        assertThat(t).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) t).getCode()).isEqualTo(code);
    }

    private DuesRoundResponses.AmountView amountOf(DuesRoundResponses.Summary s, DayOfWeek day) {
        return s.getAmounts().stream().filter(a -> a.getDayOfWeek() == day).findFirst().orElseThrow();
    }

    // ---------------------------------------------------------------- 금액 계산과 저장

    @Test
    @DisplayName("저장: 11/2~11/27은 모든 요일 4회, 기본 행사비 5,000 + 체육관비 2,000 x 4 = 13,000원")
    void create_november() {
        activateAllDays();

        DuesRoundResponses.Summary s = novemberRound();

        assertThat(s.getAmounts()).hasSize(5);
        assertThat(s.getAmounts()).allSatisfy(a -> {
            assertThat(a.getSessionCount()).isEqualTo(4);
            assertThat(a.getAmount()).isEqualTo(13000);
        });
        assertThat(s.getBaseFee()).isEqualTo(5000);
        assertThat(s.getPerSessionFee()).isEqualTo(2000);
        assertThat(amountRepository.findByRoundId(s.getId())).hasSize(5);
    }

    @Test
    @DisplayName("저장: 11/30~12/18은 모든 요일 3회, 11,000원")
    void create_december() {
        activateAllDays();

        var s = roundService.create(request("12월", d(11, 30), d(12, 18), d(12, 10)));

        assertThat(s.getAmounts()).allSatisfy(a -> {
            assertThat(a.getSessionCount()).isEqualTo(3);
            assertThat(a.getAmount()).isEqualTo(11000);
        });
    }

    @Test
    @DisplayName("저장: 기본 단가를 바꾸면 그대로 계산에 쓴다 (행사비 6,000, 체육관비 1,000 → 4회 10,000)")
    void create_customFees() {
        activateAllDays();
        var req = request("11월", d(11, 2), d(11, 27), d(11, 20));
        req.setBaseFee(6000);
        req.setPerSessionFee(1000);

        var s = roundService.create(req);

        assertThat(amountOf(s, DayOfWeek.MON).getAmount()).isEqualTo(10000);
    }

    @Test
    @DisplayName("저장: amounts는 금액만 덮어쓰고 sessionCount는 서버 계산 그대로다")
    void create_amountsOverrideOnlyAmount() {
        activateAllDays();
        var req = request("11월", d(11, 2), d(11, 27), d(11, 20));
        req.setAmounts(List.of(amount(DayOfWeek.MON, 10000), amount(DayOfWeek.FRI, 0)));

        var s = roundService.create(req);

        assertThat(amountOf(s, DayOfWeek.MON).getAmount()).isEqualTo(10000);
        assertThat(amountOf(s, DayOfWeek.MON).getSessionCount()).isEqualTo(4);
        assertThat(amountOf(s, DayOfWeek.FRI).getAmount()).isZero();
        assertThat(amountOf(s, DayOfWeek.TUE).getAmount()).isEqualTo(13000); // 안 고친 요일은 계산값
    }

    @Test
    @DisplayName("저장: 자유활동 날짜는 횟수에서 빠진다 (11/16~11/20이 자유활동이면 모든 요일 3회)")
    void create_freePeriodReducesCount() {
        activateAllDays();
        freePeriod(d(11, 16), d(11, 20));

        var s = novemberRound();

        assertThat(s.getAmounts()).allSatisfy(a -> {
            assertThat(a.getSessionCount()).isEqualTo(3);
            assertThat(a.getAmount()).isEqualTo(11000);
        });
    }

    @Test
    @DisplayName("저장: 활성 일정이 없는 요일은 금액 행이 만들어지지 않는다")
    void create_inactiveDayExcluded() {
        for (DayOfWeek day : DayOfWeek.values()) {
            schedule(day, day != DayOfWeek.WED);
        }

        var s = novemberRound();

        assertThat(s.getAmounts()).extracting(DuesRoundResponses.AmountView::getDayOfWeek)
                .containsExactly(DayOfWeek.MON, DayOfWeek.TUE, DayOfWeek.THU, DayOfWeek.FRI);
    }

    @Test
    @DisplayName("저장: 활성 요일이 하나도 없으면 INVALID_INPUT")
    void create_noActiveDay_rejected() {
        schedule(DayOfWeek.MON, false);

        assertCode(catchThrowable(this::novemberRound), "INVALID_INPUT");
        assertThat(roundRepository.count()).isZero();
    }

    @Test
    @DisplayName("저장: amounts에 이 기간에 활동이 없는 요일이 있으면 INVALID_INPUT")
    void create_amountForInactiveDay_rejected() {
        schedule(DayOfWeek.MON, true);
        schedule(DayOfWeek.TUE, false);
        var req = request("11월", d(11, 2), d(11, 27), d(11, 20));
        req.setAmounts(List.of(amount(DayOfWeek.TUE, 5000)));

        assertCode(catchThrowable(() -> roundService.create(req)), "INVALID_INPUT");
    }

    // ---------------------------------------------------------------- 저장 검증

    @Test
    @DisplayName("검증: 종료일이 시작일보다 빠르면 INVALID_INPUT")
    void validate_endBeforeStart() {
        activateAllDays();
        assertCode(catchThrowable(() -> roundService.create(request("x", d(11, 27), d(11, 2), d(11, 20)))),
                "INVALID_INPUT");
    }

    @Test
    @DisplayName("검증: 종료일이 서버 오늘보다 앞이면 INVALID_INPUT (오늘이 종료일이면 허용)")
    void validate_endBeforeToday() {
        activateAllDays();
        assertCode(catchThrowable(() -> roundService.create(request("x", d(10, 5), d(10, 25), d(11, 20)))),
                "INVALID_INPUT");

        var ok = roundService.create(request("x", d(10, 19), d(10, 26), d(11, 20)));
        assertThat(ok.getId()).isNotNull();
    }

    @Test
    @DisplayName("검증: 납부 기한이 오늘보다 앞이면 INVALID_INPUT (오늘이면 허용)")
    void validate_dueBeforeToday() {
        activateAllDays();
        assertCode(catchThrowable(() -> roundService.create(request("x", d(11, 2), d(11, 27), d(10, 25)))),
                "INVALID_INPUT");

        assertThat(roundService.create(request("x", d(11, 2), d(11, 27), d(10, 26))).getId()).isNotNull();
    }

    @Test
    @DisplayName("검증: 겹침은 OVERLAPPING_PERIOD (기존 안에서 시작, 기존을 감쌈, 하루만 맞닿음)")
    void validate_overlap() {
        activateAllDays();
        novemberRound(); // 11/2 ~ 11/27

        assertCode(catchThrowable(() -> roundService.create(request("a", d(11, 20), d(12, 5), d(12, 1)))),
                "OVERLAPPING_PERIOD"); // 새 기간이 기존 안에서 시작
        assertCode(catchThrowable(() -> roundService.create(request("b", d(10, 28), d(12, 5), d(12, 1)))),
                "OVERLAPPING_PERIOD"); // 기존을 감쌈
        assertCode(catchThrowable(() -> roundService.create(request("c", d(11, 27), d(12, 18), d(12, 1)))),
                "OVERLAPPING_PERIOD"); // 하루만 맞닿음
        assertCode(catchThrowable(() -> roundService.create(request("d", d(11, 10), d(11, 12), d(12, 1)))),
                "OVERLAPPING_PERIOD"); // 기존 안에 통째로

        assertThat(roundService.create(request("ok", d(11, 30), d(12, 18), d(12, 10))).getId()).isNotNull();
        assertThat(roundRepository.count()).isEqualTo(2);
    }

    @Test
    @DisplayName("검증: 학기가 등록돼 있으면 기간 전체가 한 학기 안이어야 한다")
    void validate_semester() {
        activateAllDays();
        semester(d(9, 2), d(11, 20));

        assertCode(catchThrowable(this::novemberRound), "INVALID_INPUT"); // 11/27이 학기 밖
        assertThat(roundService.create(request("안", d(11, 2), d(11, 20), d(11, 18))).getId()).isNotNull();
    }

    @Test
    @DisplayName("검증: 두 학기에 걸친 기간은 거절한다 (한 학기 안이어야 함)")
    void validate_spansTwoSemesters() {
        activateAllDays();
        semester(d(9, 2), d(11, 13));
        semester(d(11, 16), d(12, 18));

        assertCode(catchThrowable(this::novemberRound), "INVALID_INPUT");
    }

    @Test
    @DisplayName("검증: 학기가 하나도 없으면 학기 조건 없이 저장된다")
    void validate_noSemester() {
        activateAllDays();

        assertThat(novemberRound().getId()).isNotNull();
    }

    @Test
    @DisplayName("검증: 이름은 1~30자, 금액은 0 이상 1,000,000 이하")
    void validate_nameAndAmounts() {
        activateAllDays();
        assertCode(catchThrowable(() -> roundService.create(request(" ", d(11, 2), d(11, 27), d(11, 20)))),
                "INVALID_INPUT");
        assertCode(catchThrowable(() -> roundService.create(request("가".repeat(31), d(11, 2), d(11, 27), d(11, 20)))),
                "INVALID_INPUT");
        assertThat(roundService.create(request("가".repeat(30), d(11, 2), d(11, 27), d(11, 20))).getId()).isNotNull();

        var neg = request("n", d(11, 30), d(12, 18), d(12, 10));
        neg.setAmounts(List.of(amount(DayOfWeek.MON, -1)));
        assertCode(catchThrowable(() -> roundService.create(neg)), "INVALID_INPUT");

        var big = request("n", d(11, 30), d(12, 18), d(12, 10));
        big.setAmounts(List.of(amount(DayOfWeek.MON, 1_000_001)));
        assertCode(catchThrowable(() -> roundService.create(big)), "INVALID_INPUT");

        var edge = request("e", d(11, 30), d(12, 18), d(12, 10));
        edge.setAmounts(List.of(amount(DayOfWeek.MON, 1_000_000)));
        assertThat(roundService.create(edge).getId()).isNotNull();

        var fee = request("f", d(1, 5), d(1, 30), d(12, 10));
        fee.setBaseFee(1_000_001);
        assertCode(catchThrowable(() -> roundService.create(fee)), "INVALID_INPUT");
    }

    @Test
    @DisplayName("검증: 같은 요일이 두 번 들어간 amounts는 INVALID_INPUT")
    void validate_duplicateDay() {
        activateAllDays();
        var req = request("x", d(11, 2), d(11, 27), d(11, 20));
        req.setAmounts(List.of(amount(DayOfWeek.MON, 1), amount(DayOfWeek.MON, 2)));

        assertCode(catchThrowable(() -> roundService.create(req)), "INVALID_INPUT");
    }

    @Test
    @DisplayName("검증: 기간이 너무 길면(100일 초과) INVALID_INPUT")
    void validate_tooLong() {
        activateAllDays();
        assertCode(catchThrowable(() -> roundService.create(request("x", d(11, 2), LocalDate.of(2027, 5, 1), d(11, 20)))),
                "INVALID_INPUT");
    }

    // ---------------------------------------------------------------- 수정

    @Test
    @DisplayName("수정: 시작 전 회차는 기간을 바꾸면 횟수와 금액을 다시 계산한다")
    void update_unstarted_periodChange_recounts() {
        activateAllDays();
        var s = novemberRound(); // 4회, 13,000

        var req = request("11월", d(11, 2), d(11, 20), d(11, 18)); // 3회
        var updated = roundService.update(s.getId(), req).summary();

        assertThat(updated.getAmounts()).allSatisfy(a -> {
            assertThat(a.getSessionCount()).isEqualTo(3);
            assertThat(a.getAmount()).isEqualTo(11000);
        });
        assertThat(amountRepository.findByRoundId(s.getId())).hasSize(5);
    }

    @Test
    @DisplayName("수정: 시작 전이고 기간과 단가가 그대로면 임원이 고친 금액을 그대로 둔다 (amounts를 안 보냈을 때)")
    void update_unstarted_samePeriod_keepsManualAmounts() {
        activateAllDays();
        var req = request("11월", d(11, 2), d(11, 27), d(11, 20));
        req.setAmounts(List.of(amount(DayOfWeek.MON, 10000)));
        var s = roundService.create(req);

        var rename = request("이름만 변경", d(11, 2), d(11, 27), d(11, 22));
        var updated = roundService.update(s.getId(), rename).summary();

        assertThat(updated.getName()).isEqualTo("이름만 변경");
        assertThat(amountOf(updated, DayOfWeek.MON).getAmount()).isEqualTo(10000);
        assertThat(updated.getDueDate()).isEqualTo(d(11, 22));
    }

    @Test
    @DisplayName("수정: 시작 전 회차는 단가를 바꾸면 금액을 다시 계산한다")
    void update_unstarted_feeChange() {
        activateAllDays();
        var s = novemberRound();
        var req = request("11월", d(11, 2), d(11, 27), d(11, 20));
        req.setPerSessionFee(3000);

        var updated = roundService.update(s.getId(), req).summary();

        assertThat(amountOf(updated, DayOfWeek.MON).getAmount()).isEqualTo(5000 + 3000 * 4);
    }

    @Test
    @DisplayName("수정: 자기 자신과는 겹치지 않고, 다른 회차와 겹치면 OVERLAPPING_PERIOD")
    void update_overlap() {
        activateAllDays();
        var a = novemberRound();
        var b = roundService.create(request("12월", d(11, 30), d(12, 18), d(12, 10)));

        // 자기 기간 그대로(이름만) 저장은 겹침이 아니다
        roundService.update(b.getId(), request("12월 수정", d(11, 30), d(12, 18), d(12, 10)));
        assertCode(catchThrowable(() -> roundService.update(b.getId(), request("12월", d(11, 25), d(12, 18), d(12, 10)))),
                "OVERLAPPING_PERIOD");
        assertThat(a.getId()).isNotNull();
    }

    @Test
    @DisplayName("수정: 시작된 회차(시작일 <= 오늘)는 기간 변경이 INVALID_INPUT이고 값은 그대로다")
    void update_started_periodChangeRejected() {
        activateAllDays();
        var s = novemberRound();
        clock.set(d(11, 2)); // 시작일 당일

        assertCode(catchThrowable(() -> roundService.update(s.getId(), request("11월", d(11, 2), d(11, 20), d(11, 20)))),
                "INVALID_INPUT");
        assertCode(catchThrowable(() -> roundService.update(s.getId(), request("11월", d(11, 3), d(11, 27), d(11, 20)))),
                "INVALID_INPUT");

        DuesRound round = roundRepository.findById(s.getId()).orElseThrow();
        assertThat(round.getEndDate()).isEqualTo(d(11, 27));
    }

    @Test
    @DisplayName("수정: 시작된 회차는 단가 변경도 거절한다")
    void update_started_feeChangeRejected() {
        activateAllDays();
        var s = novemberRound();
        clock.set(d(11, 10));
        var req = request("11월", d(11, 2), d(11, 27), d(11, 20));
        req.setPerSessionFee(3000);

        assertCode(catchThrowable(() -> roundService.update(s.getId(), req)), "INVALID_INPUT");
    }

    @Test
    @DisplayName("수정: 시작된 회차도 이름, 기한, 요일별 금액은 고칠 수 있고 sessionCount는 그대로다")
    void update_started_allowsNameDueAmounts() {
        activateAllDays();
        var s = novemberRound();
        clock.set(d(11, 10));
        var req = request("새 이름", d(11, 2), d(11, 27), d(11, 25));
        req.setAmounts(List.of(amount(DayOfWeek.WED, 9000)));

        var updated = roundService.update(s.getId(), req).summary();

        assertThat(updated.getName()).isEqualTo("새 이름");
        assertThat(updated.getDueDate()).isEqualTo(d(11, 25));
        assertThat(amountOf(updated, DayOfWeek.WED).getAmount()).isEqualTo(9000);
        assertThat(amountOf(updated, DayOfWeek.WED).getSessionCount()).isEqualTo(4); // 금액만 고쳤다
        assertThat(amountOf(updated, DayOfWeek.MON).getAmount()).isEqualTo(13000);
    }

    @Test
    @DisplayName("수정: 기한이 안 바뀌면 이미 지난 기한이어도 이름만 고칠 수 있고, 기한을 과거로 바꾸면 거절한다")
    void update_dueDateRules() {
        activateAllDays();
        var s = novemberRound(); // 기한 11/20
        clock.set(d(11, 25)); // 기한이 지난 뒤

        var keepDue = roundService.update(s.getId(), request("이름", d(11, 2), d(11, 27), d(11, 20))).summary();
        assertThat(keepDue.getName()).isEqualTo("이름");

        assertCode(catchThrowable(() -> roundService.update(s.getId(), request("이름", d(11, 2), d(11, 27), d(11, 24)))),
                "INVALID_INPUT");
    }

    @Test
    @DisplayName("수정: 없는 회차는 RESOURCE_NOT_FOUND")
    void update_notFound() {
        assertCode(catchThrowable(() -> roundService.update(999L, request("x", d(11, 2), d(11, 27), d(11, 20)))),
                "RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("수정: 시작된 회차에 없는 요일 금액은 INVALID_INPUT")
    void update_started_unknownDay() {
        schedule(DayOfWeek.MON, true);
        var s = roundService.create(request("x", d(11, 2), d(11, 27), d(11, 20)));
        clock.set(d(11, 10));
        var req = request("x", d(11, 2), d(11, 27), d(11, 20));
        req.setAmounts(List.of(amount(DayOfWeek.TUE, 1000)));

        assertCode(catchThrowable(() -> roundService.update(s.getId(), req)), "INVALID_INPUT");
    }

    // ---------------------------------------------------------------- 삭제

    @Test
    @DisplayName("삭제: 시작 전 회차는 지워지고 금액, 상태, 독촉 기록도 함께 지워진다")
    void delete_unstarted() {
        activateAllDays();
        var s = novemberRound();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", g);
        paymentService.raise(s.getId(), m.getId(), DuesLevel.OPENED, m.getId());

        roundService.delete(s.getId());

        assertThat(roundRepository.count()).isZero();
        assertThat(amountRepository.count()).isZero();
        assertThat(paymentRepository.count()).isZero();
    }

    @Test
    @DisplayName("삭제: 시작일이 오늘이거나 지난 회차는 INVALID_INPUT이고 그대로 남는다")
    void delete_startedRejected() {
        activateAllDays();
        var s = novemberRound();

        clock.set(d(11, 2));
        assertCode(catchThrowable(() -> roundService.delete(s.getId())), "INVALID_INPUT");
        clock.set(d(11, 15));
        assertCode(catchThrowable(() -> roundService.delete(s.getId())), "INVALID_INPUT");

        assertThat(roundRepository.count()).isEqualTo(1);
        assertThat(amountRepository.count()).isEqualTo(5);
    }

    @Test
    @DisplayName("삭제: 없는 회차는 RESOURCE_NOT_FOUND")
    void delete_notFound() {
        assertCode(catchThrowable(() -> roundService.delete(404L)), "RESOURCE_NOT_FOUND");
    }

    // ---------------------------------------------------------------- 목록과 미리보기

    @Test
    @DisplayName("목록: 최신순(시작일 내림차순)이고 요일별 금액이 붙는다")
    void list_newestFirst() {
        activateAllDays();
        novemberRound();
        roundService.create(request("12월", d(11, 30), d(12, 18), d(12, 10)));

        var list = roundService.list();

        assertThat(list).extracting(DuesRoundResponses.Summary::getName).containsExactly("12월", "11월 1차");
        assertThat(list.get(0).getAmounts()).hasSize(5);
    }

    @Test
    @DisplayName("미리보기: 요일별 횟수, 날짜, 금액, 조 목록을 주고 아무것도 저장하지 않는다")
    void preview_basic() {
        activateAllDays();
        Group mon1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group mon2 = group(DayOfWeek.MON, TimeSlot.SLOT_15_17);
        group(DayOfWeek.WED, TimeSlot.SLOT_13_15);

        var p = roundService.preview("2026-11-02", "2026-11-27", null, null);

        assertThat(p.getBaseFee()).isEqualTo(5000);
        assertThat(p.getPerSessionFee()).isEqualTo(2000);
        assertThat(p.getDays()).hasSize(5);
        var mon = p.getDays().get(0);
        assertThat(mon.getDayOfWeek()).isEqualTo(DayOfWeek.MON);
        assertThat(mon.getSessionCount()).isEqualTo(4);
        assertThat(mon.getAmount()).isEqualTo(13000);
        assertThat(mon.getDates()).containsExactly(d(11, 2), d(11, 9), d(11, 16), d(11, 23));
        assertThat(mon.getGroups()).extracting(DuesRoundResponses.GroupRef::getGroupId)
                .containsExactlyInAnyOrder(mon1.getId(), mon2.getId());
        assertThat(p.getDays().get(1).getGroups()).isEmpty(); // 화요일은 조가 없다
        assertThat(roundRepository.count()).isZero();
        assertThat(amountRepository.count()).isZero();
    }

    @Test
    @DisplayName("미리보기: 자유활동 날짜와 기간 목록, 직전 회차 종료일, 빠지는 평일, 겹치는 회차를 정보로 준다 (오류 아님)")
    void preview_warnings() {
        activateAllDays();
        freePeriod(d(12, 7), d(12, 8));
        novemberRound(); // ~ 11/27

        var p = roundService.preview("2026-12-02", "2026-12-18", "6000", "1000");

        assertThat(p.getBaseFee()).isEqualTo(6000);
        assertThat(p.getPreviousRoundEndDate()).isEqualTo(d(11, 27));
        assertThat(p.getGapWeekdays()).containsExactly(d(11, 30), d(12, 1)); // 월, 화
        assertThat(p.getFreePeriods()).hasSize(1);
        assertThat(p.getDays().get(0).getFreeDates()).containsExactly(d(12, 7)); // 월요일
        assertThat(p.getDays().get(0).getSessionCount()).isEqualTo(1); // 월요일은 12/7, 12/14 중 12/7이 자유활동이라 12/14만
        assertThat(p.getOverlappingRounds()).isEmpty();

        var overlapping = roundService.preview("2026-11-20", "2026-12-05", null, null);
        assertThat(overlapping.getOverlappingRounds()).extracting(DuesRoundResponses.RoundRef::getName)
                .containsExactly("11월 1차");
    }

    @Test
    @DisplayName("미리보기: 학기 밖 날짜는 outOfSemesterDates로 따로 나온다")
    void preview_outOfSemester() {
        activateAllDays();
        semester(d(9, 2), d(11, 12));

        var p = roundService.preview("2026-11-02", "2026-11-27", null, null);

        assertThat(p.getDays().get(0).getSessionCount()).isEqualTo(2); // 월 11/2, 11/9
        assertThat(p.getDays().get(0).getOutOfSemesterDates()).containsExactly(d(11, 16), d(11, 23));
    }

    @Test
    @DisplayName("미리보기: 날짜 형식 오류, 빠진 날짜, 시작일 > 종료일, 정수가 아닌 금액은 INVALID_INPUT")
    void preview_badInput() {
        assertCode(catchThrowable(() -> roundService.preview("2026/11/02", "2026-11-27", null, null)), "INVALID_INPUT");
        assertCode(catchThrowable(() -> roundService.preview(null, "2026-11-27", null, null)), "INVALID_INPUT");
        assertCode(catchThrowable(() -> roundService.preview("2026-11-27", "2026-11-02", null, null)), "INVALID_INPUT");
        assertCode(catchThrowable(() -> roundService.preview("2026-11-02", "2026-11-27", "abc", null)), "INVALID_INPUT");
        assertCode(catchThrowable(() -> roundService.preview("2026-11-02", "2026-11-27", "-1", null)), "INVALID_INPUT");
    }

    // ---------------------------------------------------------------- 상세와 대상 부원

    @Test
    @DisplayName("상세: 대상은 ACTIVE이고 삭제 안 됐고 조가 있고 그 조의 요일 금액 행이 있는 부원뿐이다")
    void detail_targets() {
        for (DayOfWeek day : DayOfWeek.values()) {
            schedule(day, day != DayOfWeek.FRI); // 금요일은 일정이 꺼져 있다
        }
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group fri = group(DayOfWeek.FRI, TimeSlot.SLOT_15_17);
        User in = member("가", mon);
        member("금요일", fri);                      // 금액 행이 없는 요일
        member("조없음", null);                     // 조 없음
        user("대기", Status.PENDING, Role.MEMBER, mon); // ACTIVE 아님
        User gone = member("탈퇴", mon);
        gone.withdraw();
        userRepository.save(gone);
        var s = novemberRound();

        var detail = roundService.detail(s.getId());

        assertThat(detail.getMembers()).extracting(DuesRoundResponses.MemberStatus::getUserId).containsExactly(in.getId());
        assertThat(detail.getGroups()).extracting(DuesRoundResponses.GroupStatus::getGroupId).containsExactly(mon.getId());
    }

    @Test
    @DisplayName("상세: 조별 인원, 예상 금액, 1차 이상 수, 2차 수와 전체 예상 금액이 맞다")
    void detail_groupNumbers() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group wed = group(DayOfWeek.WED, TimeSlot.SLOT_13_15);
        User a = member("가", mon);
        User b = member("나", mon);
        User c = member("다", mon);
        User d = member("라", wed);
        var req = request("11월", d(11, 2), d(11, 27), d(11, 20));
        req.setAmounts(List.of(amount(DayOfWeek.WED, 9000)));
        var s = roundService.create(req);
        paymentService.raise(s.getId(), a.getId(), DuesLevel.OPENED, a.getId());
        paymentService.raise(s.getId(), b.getId(), DuesLevel.CONFIRMED, b.getId());
        roundService.setPayment(s.getId(), d.getId(), true, 1L);

        var detail = roundService.detail(s.getId());

        var monStatus = detail.getGroups().get(0);
        assertThat(monStatus.getMemberCount()).isEqualTo(3);
        assertThat(monStatus.getExpectedAmount()).isEqualTo(3 * 13000);
        assertThat(monStatus.getCheckedCount()).isEqualTo(2);   // 1차 + 2차
        assertThat(monStatus.getConfirmedCount()).isEqualTo(1);
        var wedStatus = detail.getGroups().get(1);
        assertThat(wedStatus.getExpectedAmount()).isEqualTo(9000);
        assertThat(wedStatus.getConfirmedCount()).isEqualTo(1);
        assertThat(detail.getTotalExpectedAmount()).isEqualTo(3 * 13000 + 9000);
        assertThat(detail.getMembers()).extracting(DuesRoundResponses.MemberStatus::getLevel)
                .containsExactly(DuesLevel.OPENED, DuesLevel.CONFIRMED, DuesLevel.NONE, DuesLevel.CONFIRMED);
        assertThat(c.getId()).isNotNull();
    }

    @Test
    @DisplayName("상세: 다른 회차에서 낸 상태는 이 회차에 섞이지 않는다")
    void detail_otherRoundStateNotMixed() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", mon);
        var first = roundService.create(request("12월", d(11, 30), d(12, 18), d(12, 10)));
        var second = novemberRound();
        paymentService.raise(first.getId(), m.getId(), DuesLevel.CONFIRMED, m.getId());

        var detail = roundService.detail(second.getId());

        assertThat(detail.getMembers()).singleElement()
                .satisfies(x -> assertThat(x.getLevel()).isEqualTo(DuesLevel.NONE));
        assertThat(detail.getGroups().get(0).getCheckedCount()).isZero();
    }

    @Test
    @DisplayName("상세: 없는 회차는 RESOURCE_NOT_FOUND")
    void detail_notFound() {
        assertCode(catchThrowable(() -> roundService.detail(1L)), "RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("상세: 부원 수가 늘어도 쿼리 수가 같다 (N+1이 없다)")
    void detail_queryCountConstant() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group wed = group(DayOfWeek.WED, TimeSlot.SLOT_15_17);
        var s = novemberRound();
        for (int i = 0; i < 3; i++) {
            User u = member("작은" + i, i % 2 == 0 ? mon : wed);
            paymentService.raise(s.getId(), u.getId(), DuesLevel.OPENED, u.getId());
        }
        Statistics stats = emf.unwrap(SessionFactory.class).getStatistics();
        em.clear();
        stats.clear();
        roundService.detail(s.getId());
        long small = stats.getPrepareStatementCount();

        for (int i = 0; i < 40; i++) {
            User u = member("많은" + i, i % 2 == 0 ? mon : wed);
            if (i % 3 == 0) {
                paymentService.raise(s.getId(), u.getId(), DuesLevel.CONFIRMED, u.getId());
            }
        }
        em.clear();
        stats.clear();
        var detail = roundService.detail(s.getId());
        long large = stats.getPrepareStatementCount();

        assertThat(detail.getMembers()).hasSize(43);
        assertThat(large).isEqualTo(small);
        assertThat(small).isLessThanOrEqualTo(6);
    }

    // ---------------------------------------------------------------- 임원이 상태를 직접 설정

    @Test
    @DisplayName("임원 체크: true는 CONFIRMED(updated_by=임원), 다시 호출해도 같다 (멱등)")
    void setPayment_checkTrue() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", mon);
        var s = novemberRound();

        var first = roundService.setPayment(s.getId(), m.getId(), true, 77L);
        var second = roundService.setPayment(s.getId(), m.getId(), true, 88L);

        assertThat(first.getLevel()).isEqualTo(DuesLevel.CONFIRMED);
        assertThat(second.getLevel()).isEqualTo(DuesLevel.CONFIRMED);
        var row = paymentRepository.findByRoundIdAndUserId(s.getId(), m.getId()).orElseThrow();
        assertThat(row.getUpdatedByUserId()).isEqualTo(77L); // 두 번째 호출은 아무것도 바꾸지 않았다
        assertThat(paymentRepository.count()).isEqualTo(1);
    }

    @Test
    @DisplayName("임원 체크 해제: NONE과 reverted_at이 남고, 이미 미납이면 그대로다")
    void setPayment_revert() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", mon);
        User untouched = member("나", mon);
        var s = novemberRound();
        roundService.setPayment(s.getId(), m.getId(), true, 77L);

        var reverted = roundService.setPayment(s.getId(), m.getId(), false, 78L);
        var noChange = roundService.setPayment(s.getId(), untouched.getId(), false, 78L);

        assertThat(reverted.getLevel()).isEqualTo(DuesLevel.NONE);
        assertThat(reverted.getRevertedAt()).isNotNull();
        assertThat(paymentRepository.findByRoundIdAndUserId(s.getId(), m.getId()).orElseThrow().getUpdatedByUserId())
                .isEqualTo(78L);
        assertThat(noChange.getLevel()).isEqualTo(DuesLevel.NONE);
        assertThat(noChange.getRevertedAt()).isNull();
        assertThat(paymentRepository.findByRoundIdAndUserId(s.getId(), untouched.getId())).isEmpty(); // 기록을 안 만든다
    }

    @Test
    @DisplayName("임원 체크: 두 번 해제해도 reverted_at이 처음 시각 그대로다 (멱등)")
    void setPayment_revertTwice() {
        activateAllDays();
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User m = member("가", mon);
        var s = novemberRound();
        roundService.setPayment(s.getId(), m.getId(), true, 1L);
        roundService.setPayment(s.getId(), m.getId(), false, 1L);
        var first = paymentRepository.findByRoundIdAndUserId(s.getId(), m.getId()).orElseThrow().getRevertedAt();
        clock.set(d(10, 30));

        roundService.setPayment(s.getId(), m.getId(), false, 1L);

        assertThat(paymentRepository.findByRoundIdAndUserId(s.getId(), m.getId()).orElseThrow().getRevertedAt())
                .isEqualTo(first);
    }

    @Test
    @DisplayName("임원 체크: 회차나 부원이 없으면 404, ACTIVE가 아니면 409 MEMBER_NOT_ACTIVE, 조나 요일 금액이 없으면 404")
    void setPayment_errors() {
        for (DayOfWeek day : DayOfWeek.values()) {
            schedule(day, day != DayOfWeek.FRI);
        }
        Group mon = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group fri = group(DayOfWeek.FRI, TimeSlot.SLOT_13_15);
        var s = novemberRound();
        User pending = user("대기", Status.PENDING, Role.MEMBER, mon);
        User noGroup = member("조없음", null);
        User friday = member("금요일", fri);
        User ok = member("가", mon);
        User withdrawn = member("탈퇴", mon);
        withdrawn.withdraw();
        userRepository.save(withdrawn);

        assertCode(catchThrowable(() -> roundService.setPayment(999L, ok.getId(), true, 1L)), "RESOURCE_NOT_FOUND");
        assertCode(catchThrowable(() -> roundService.setPayment(s.getId(), 999L, true, 1L)), "RESOURCE_NOT_FOUND");
        assertCode(catchThrowable(() -> roundService.setPayment(s.getId(), withdrawn.getId(), true, 1L)), "RESOURCE_NOT_FOUND");
        assertCode(catchThrowable(() -> roundService.setPayment(s.getId(), pending.getId(), true, 1L)), "MEMBER_NOT_ACTIVE");
        assertCode(catchThrowable(() -> roundService.setPayment(s.getId(), noGroup.getId(), true, 1L)), "RESOURCE_NOT_FOUND");
        assertCode(catchThrowable(() -> roundService.setPayment(s.getId(), friday.getId(), true, 1L)), "RESOURCE_NOT_FOUND");
        assertThat(roundService.setPayment(s.getId(), ok.getId(), true, 1L).getLevel()).isEqualTo(DuesLevel.CONFIRMED);
        assertThat(paymentRepository.count()).isEqualTo(1);
    }

    @Test
    @DisplayName("요일별 금액 행 수정은 같은 요일의 모든 조에 적용된다 (1-3시조와 3-5시조는 같은 금액)")
    void sameDaySameAmount() {
        activateAllDays();
        Group a = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group b = group(DayOfWeek.MON, TimeSlot.SLOT_15_17);
        User ua = member("가", a);
        User ub = member("나", b);
        var req = request("11월", d(11, 2), d(11, 27), d(11, 20));
        req.setAmounts(List.of(amount(DayOfWeek.MON, 12000)));
        var s = roundService.create(req);

        var detail = roundService.detail(s.getId());

        assertThat(detail.getGroups()).extracting(DuesRoundResponses.GroupStatus::getExpectedAmount)
                .containsExactly(12000, 12000);
        assertThat(ua.getId()).isNotEqualTo(ub.getId());
        DuesRoundAmount mon = amountRepository.findByRoundId(s.getId()).stream()
                .filter(x -> x.getDayOfWeek() == DayOfWeek.MON).findFirst().orElseThrow();
        assertThat(mon.getAmount()).isEqualTo(12000);
    }
}
