package com.smash.domain.semester;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;

class SemesterTest {

    private static final LocalDate START = LocalDate.of(2026, 9, 2);
    private static final LocalDate END = LocalDate.of(2026, 12, 16);

    private final Semester semester = Semester.builder().startDate(START).endDate(END).build();

    @Test
    @DisplayName("양 끝 포함: 시작일 당일과 종강일 당일은 학기 안이다")
    void contains_bothEndsInclusive() {
        assertThat(semester.contains(START)).isTrue();
        assertThat(semester.contains(END)).isTrue();
    }

    @Test
    @DisplayName("시작일 전날과 종강 다음 날은 학기 밖이다")
    void contains_justOutside() {
        assertThat(semester.contains(START.minusDays(1))).isFalse();
        assertThat(semester.contains(END.plusDays(1))).isFalse();
    }

    @Test
    @DisplayName("학기 한가운데는 학기 안이다")
    void contains_middle() {
        assertThat(semester.contains(LocalDate.of(2026, 10, 20))).isTrue();
    }

    @Test
    @DisplayName("하루짜리 학기(시작일 = 종강일)는 그 날만 학기 안이다")
    void contains_oneDay() {
        Semester oneDay = Semester.builder().startDate(START).endDate(START).build();

        assertThat(oneDay.contains(START)).isTrue();
        assertThat(oneDay.contains(START.plusDays(1))).isFalse();
        assertThat(oneDay.contains(START.minusDays(1))).isFalse();
    }

    @Test
    @DisplayName("수정하면 날짜가 바뀐다")
    void update_changesDates() {
        semester.update(LocalDate.of(2027, 3, 2), LocalDate.of(2027, 6, 18));

        assertThat(semester.getStartDate()).isEqualTo(LocalDate.of(2027, 3, 2));
        assertThat(semester.getEndDate()).isEqualTo(LocalDate.of(2027, 6, 18));
    }
}
