package com.smash.api.guarantee;

import com.smash.api.guarantee.GuaranteePeriods.RoundSpan;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/** 보장 기간 규칙(순수): 회차 안, 회차 사이, 회차 없음, 양 끝, 연말 연초, 윤년 */
class GuaranteePeriodsTest {

    static LocalDate d(int y, int m, int day) {
        return LocalDate.of(y, m, day);
    }

    static final RoundSpan NOV = new RoundSpan(1L, "11월 1차", d(2026, 11, 2), d(2026, 11, 27));
    static final RoundSpan DEC = new RoundSpan(2L, "11월 2차", d(2026, 11, 30), d(2026, 12, 18));

    private void assertPeriod(GuaranteePeriod p, LocalDate start, LocalDate end, PeriodKind kind) {
        assertThat(p.startDate()).isEqualTo(start);
        assertThat(p.endDate()).isEqualTo(end);
        assertThat(p.kind()).isEqualTo(kind);
    }

    @Test
    @DisplayName("회차 안의 날짜는 그 회차 기간이다 (id와 이름 포함)")
    void insideRound() {
        var p = GuaranteePeriods.periodFor(d(2026, 11, 15), List.of(NOV, DEC));

        assertPeriod(p, d(2026, 11, 2), d(2026, 11, 27), PeriodKind.ROUND);
        assertThat(p.roundId()).isEqualTo(1L);
        assertThat(p.label()).isEqualTo("11월 1차");
    }

    @Test
    @DisplayName("회차의 시작일과 종료일 당일은 그 회차이고, 하루 앞뒤는 회차가 아니다")
    void roundBoundaries() {
        var rounds = List.of(NOV, DEC);

        assertThat(GuaranteePeriods.periodFor(d(2026, 11, 2), rounds).kind()).isEqualTo(PeriodKind.ROUND);
        assertThat(GuaranteePeriods.periodFor(d(2026, 11, 27), rounds).roundId()).isEqualTo(1L);
        assertThat(GuaranteePeriods.periodFor(d(2026, 11, 30), rounds).roundId()).isEqualTo(2L);
        assertThat(GuaranteePeriods.periodFor(d(2026, 11, 1), rounds).kind()).isEqualTo(PeriodKind.CALENDAR);
        assertThat(GuaranteePeriods.periodFor(d(2026, 11, 28), rounds).kind()).isEqualTo(PeriodKind.CALENDAR);
        assertThat(GuaranteePeriods.periodFor(d(2026, 11, 29), rounds).kind()).isEqualTo(PeriodKind.CALENDAR);
    }

    @Test
    @DisplayName("회차 사이의 빈 구간은 그 구간만이다 (11/28~11/29)")
    void gapBetweenRounds() {
        var p = GuaranteePeriods.periodFor(d(2026, 11, 28), List.of(NOV, DEC));

        assertPeriod(p, d(2026, 11, 28), d(2026, 11, 29), PeriodKind.CALENDAR);
        assertThat(p.roundId()).isNull();
        assertThat(p.label()).isEqualTo("11월");
        assertThat(GuaranteePeriods.periodFor(d(2026, 11, 29), List.of(NOV, DEC)).startDate()).isEqualTo(d(2026, 11, 28));
    }

    @Test
    @DisplayName("한 달 안에서 회차 앞과 뒤의 구간이 각각 잘린다 (11/10~11/20 회차: 앞 11/1~11/9, 뒤 11/21~11/30)")
    void cutBeforeAndAfterRoundWithinMonth() {
        var mid = List.of(new RoundSpan(7L, "중간", d(2026, 11, 10), d(2026, 11, 20)));

        assertPeriod(GuaranteePeriods.periodFor(d(2026, 11, 5), mid), d(2026, 11, 1), d(2026, 11, 9), PeriodKind.CALENDAR);
        assertPeriod(GuaranteePeriods.periodFor(d(2026, 11, 9), mid), d(2026, 11, 1), d(2026, 11, 9), PeriodKind.CALENDAR);
        assertPeriod(GuaranteePeriods.periodFor(d(2026, 11, 21), mid), d(2026, 11, 21), d(2026, 11, 30), PeriodKind.CALENDAR);
        assertPeriod(GuaranteePeriods.periodFor(d(2026, 11, 30), mid), d(2026, 11, 21), d(2026, 11, 30), PeriodKind.CALENDAR);
    }

    @Test
    @DisplayName("회차가 하나도 없으면 달력 월 전체다 (31일 달, 30일 달)")
    void noRounds_wholeMonth() {
        assertPeriod(GuaranteePeriods.periodFor(d(2026, 10, 15), List.of()), d(2026, 10, 1), d(2026, 10, 31), PeriodKind.CALENDAR);
        assertPeriod(GuaranteePeriods.periodFor(d(2026, 11, 1), List.of()), d(2026, 11, 1), d(2026, 11, 30), PeriodKind.CALENDAR);
        assertPeriod(GuaranteePeriods.periodFor(d(2026, 11, 30), List.of()), d(2026, 11, 1), d(2026, 11, 30), PeriodKind.CALENDAR);
        assertThat(GuaranteePeriods.periodFor(d(2026, 10, 15), List.of()).label()).isEqualTo("10월");
    }

    @Test
    @DisplayName("윤년 2월은 29일까지, 평년 2월은 28일까지다")
    void february() {
        assertPeriod(GuaranteePeriods.periodFor(d(2028, 2, 10), List.of()), d(2028, 2, 1), d(2028, 2, 29), PeriodKind.CALENDAR);
        assertPeriod(GuaranteePeriods.periodFor(d(2027, 2, 10), List.of()), d(2027, 2, 1), d(2027, 2, 28), PeriodKind.CALENDAR);
        assertPeriod(GuaranteePeriods.periodFor(d(2028, 2, 29), List.of()), d(2028, 2, 1), d(2028, 2, 29), PeriodKind.CALENDAR);
    }

    @Test
    @DisplayName("회차가 연말에서 연초로 걸치면 한 회차이고, 앞 12월과 뒤 1월의 빈 구간이 따로 잘린다")
    void yearEndRound() {
        var rounds = List.of(new RoundSpan(9L, "겨울", d(2026, 12, 21), d(2027, 1, 15)));

        assertPeriod(GuaranteePeriods.periodFor(d(2026, 12, 31), rounds), d(2026, 12, 21), d(2027, 1, 15), PeriodKind.ROUND);
        assertPeriod(GuaranteePeriods.periodFor(d(2027, 1, 1), rounds), d(2026, 12, 21), d(2027, 1, 15), PeriodKind.ROUND);
        assertPeriod(GuaranteePeriods.periodFor(d(2026, 12, 10), rounds), d(2026, 12, 1), d(2026, 12, 20), PeriodKind.CALENDAR);
        assertPeriod(GuaranteePeriods.periodFor(d(2027, 1, 20), rounds), d(2027, 1, 16), d(2027, 1, 31), PeriodKind.CALENDAR);
    }

    @Test
    @DisplayName("지난 달에 끝난 회차나 다음 달에 시작하는 회차는 이번 달 구간을 자르지 않는다")
    void roundsInOtherMonthsDoNotCut() {
        var rounds = List.of(new RoundSpan(1L, "10월", d(2026, 10, 5), d(2026, 10, 30)),
                new RoundSpan(2L, "12월", d(2026, 12, 7), d(2026, 12, 25)));

        assertPeriod(GuaranteePeriods.periodFor(d(2026, 11, 15), rounds), d(2026, 11, 1), d(2026, 11, 30), PeriodKind.CALENDAR);
    }

    @Test
    @DisplayName("회차가 달 마지막 날까지이거나 첫날부터면, 남은 구간은 그 날 하루 뒤나 앞부터다")
    void roundTouchesMonthEdge() {
        var rounds = List.of(new RoundSpan(1L, "앞", d(2026, 11, 1), d(2026, 11, 10)),
                new RoundSpan(2L, "뒤", d(2026, 11, 25), d(2026, 11, 30)));

        assertPeriod(GuaranteePeriods.periodFor(d(2026, 11, 15), rounds), d(2026, 11, 11), d(2026, 11, 24), PeriodKind.CALENDAR);
    }

    @Test
    @DisplayName("입력 순서와 상관없이 같은 결과다")
    void orderIndependent() {
        assertThat(GuaranteePeriods.periodFor(d(2026, 11, 28), List.of(DEC, NOV)))
                .isEqualTo(GuaranteePeriods.periodFor(d(2026, 11, 28), List.of(NOV, DEC)));
    }

    @Test
    @DisplayName("범위를 덮는 기간 목록: 빈틈과 겹침 없이 이어진다 (11/20~12/10 → 11월 1차, 11/28~29, 11월 2차)")
    void periodsCovering_contiguous() {
        var list = GuaranteePeriods.periodsCovering(d(2026, 11, 20), d(2026, 12, 10), List.of(NOV, DEC));

        assertThat(list).extracting(GuaranteePeriod::kind)
                .containsExactly(PeriodKind.ROUND, PeriodKind.CALENDAR, PeriodKind.ROUND);
        assertThat(list).extracting(GuaranteePeriod::startDate)
                .containsExactly(d(2026, 11, 2), d(2026, 11, 28), d(2026, 11, 30));
        for (int i = 1; i < list.size(); i++) {
            assertThat(list.get(i).startDate()).isEqualTo(list.get(i - 1).endDate().plusDays(1));
        }
    }

    @Test
    @DisplayName("범위를 덮는 기간 목록: 회차가 없으면 걸친 달마다 하나 (연말 연초 포함)")
    void periodsCovering_noRounds() {
        var list = GuaranteePeriods.periodsCovering(d(2026, 12, 20), d(2027, 2, 3), List.of());

        assertThat(list).extracting(GuaranteePeriod::label).containsExactly("12월", "1월", "2월");
        assertThat(list.get(0).startDate()).isEqualTo(d(2026, 12, 1));
        assertThat(list.get(2).endDate()).isEqualTo(d(2027, 2, 28));
    }

    @Test
    @DisplayName("범위를 덮는 기간 목록: 범위의 모든 날짜가 정확히 한 기간에 속한다")
    void periodsCovering_everyDateExactlyOnePeriod() {
        var rounds = List.of(NOV, DEC);
        var list = GuaranteePeriods.periodsCovering(d(2026, 11, 1), d(2026, 12, 31), rounds);

        for (LocalDate date = d(2026, 11, 1); !date.isAfter(d(2026, 12, 31)); date = date.plusDays(1)) {
            final LocalDate x = date;
            assertThat(list.stream().filter(p -> p.contains(x)).count()).as(x.toString()).isEqualTo(1);
            assertThat(list.stream().filter(p -> p.contains(x)).findFirst().orElseThrow())
                    .isEqualTo(GuaranteePeriods.periodFor(x, rounds));
        }
    }

    @Test
    @DisplayName("끝난 기간 판정: 종료일 당일은 진행 중이고 다음 날부터 끝난 기간이다")
    void endedBefore() {
        var p = GuaranteePeriods.periodFor(d(2026, 11, 15), List.of(NOV));

        assertThat(p.endedBefore(d(2026, 11, 27))).isFalse();
        assertThat(p.endedBefore(d(2026, 11, 28))).isTrue();
        assertThat(p.endedBefore(d(2026, 11, 2))).isFalse();
    }
}
