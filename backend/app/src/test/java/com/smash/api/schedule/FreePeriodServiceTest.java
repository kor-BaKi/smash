package com.smash.api.schedule;

import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.FreePeriod;
import com.smash.domain.activity.FreePeriodRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.test.util.ReflectionTestUtils;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Collections;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * 자유활동 기간: 겹침(양끝 포함), 이미 끝난 기간 거절(오늘 경계), 수정(자기 자신 제외, 404).
 * 시계는 2026-05-20(한국 시간 정오)로 고정한다.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class FreePeriodServiceTest {

    static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");
    static final Clock CLOCK = Clock.fixed(
            LocalDate.of(2026, 5, 20).atTime(12, 0).atZone(SEOUL).toInstant(), SEOUL);

    @Mock
    private FreePeriodRepository freePeriodRepository;

    private FreePeriodService service;

    @BeforeEach
    void setUp() {
        service = new FreePeriodService(freePeriodRepository, CLOCK);
        when(freePeriodRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
    }

    private static LocalDate d(int m, int day) {
        return LocalDate.of(2026, m, day);
    }

    private static FreePeriodRequest request(LocalDate s, LocalDate e) {
        FreePeriodRequest r = new FreePeriodRequest();
        r.setStartDate(s);
        r.setEndDate(e);
        return r;
    }

    private FreePeriod existing(long id, LocalDate s, LocalDate e) {
        FreePeriod p = FreePeriod.builder().startDate(s).endDate(e).build();
        ReflectionTestUtils.setField(p, "id", id);
        return p;
    }

    private void assertBusiness(Throwable thrown, String code) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo(code);
    }

    @Test
    @DisplayName("자유활동 기간이 없으면 getAll은 빈 리스트를 반환한다")
    void getAll_noPeriods_returnsEmptyList() {
        when(freePeriodRepository.findAll()).thenReturn(Collections.emptyList());
        assertThat(service.getAll()).isEmpty();
    }

    @Test
    @DisplayName("getAll은 시작일 순서로 돌려준다")
    void getAll_sortedByStart() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(
                existing(2, d(8, 1), d(8, 5)), existing(1, d(6, 1), d(6, 5))));
        assertThat(service.getAll()).extracting(FreePeriodResponse::getId).containsExactly(1L, 2L);
    }

    // ---------------------------------------------------------------- 겹침 (기존 6/10 ~ 6/20)

    @Test
    @DisplayName("겹치는 경우: 새 기간이 기존을 감싼다 (6/1~6/30)")
    void overlap_newSurroundsExisting() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(existing(1, d(6, 10), d(6, 20))));
        assertBusiness(catchThrowable(() -> service.add(request(d(6, 1), d(6, 30)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹치는 경우: 기존이 새 기간을 감싼다 (6/12~6/15)")
    void overlap_existingSurroundsNew() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(existing(1, d(6, 10), d(6, 20))));
        assertBusiness(catchThrowable(() -> service.add(request(d(6, 12), d(6, 15)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹치는 경우: 새 기간이 앞쪽에 걸친다 (6/1~6/15)")
    void overlap_newOverlapsFront() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(existing(1, d(6, 10), d(6, 20))));
        assertBusiness(catchThrowable(() -> service.add(request(d(6, 1), d(6, 15)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹치는 경우: 새 기간의 시작일이 기존 기간 안에 들고 끝이 밖이다 (6/15~7/5): 예전에는 통과하던 허점")
    void overlap_newStartsInsideExisting() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(existing(1, d(6, 10), d(6, 20))));
        assertBusiness(catchThrowable(() -> service.add(request(d(6, 15), d(7, 5)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹치는 경우: 새 기간이 기존의 끝날 하루만 걸친다 (6/20~6/30)")
    void overlap_touchesExistingEnd() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(existing(1, d(6, 10), d(6, 20))));
        assertBusiness(catchThrowable(() -> service.add(request(d(6, 20), d(6, 30)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹치는 경우: 새 기간이 기존의 시작일 하루만 걸친다 (6/1~6/10)")
    void overlap_touchesExistingStart() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(existing(1, d(6, 10), d(6, 20))));
        assertBusiness(catchThrowable(() -> service.add(request(d(6, 1), d(6, 10)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹치는 경우: 같은 기간이다")
    void overlap_identical() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(existing(1, d(6, 10), d(6, 20))));
        assertBusiness(catchThrowable(() -> service.add(request(d(6, 10), d(6, 20)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹치지 않는 경우: 하루 앞(6/1~6/9)과 하루 뒤(6/21~6/30)는 추가된다")
    void noOverlap_adjacentDays() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(existing(1, d(6, 10), d(6, 20))));
        assertThat(service.add(request(d(6, 1), d(6, 9))).getEndDate()).isEqualTo(d(6, 9));
        assertThat(service.add(request(d(6, 21), d(6, 30))).getStartDate()).isEqualTo(d(6, 21));
    }

    @Test
    @DisplayName("겹치지 않는 경우: 멀리 떨어진 기간과 기존이 없을 때")
    void noOverlap_farAway() {
        when(freePeriodRepository.findAll()).thenReturn(List.of(existing(1, d(6, 10), d(6, 20))));
        service.add(request(d(8, 1), d(8, 31)));
        when(freePeriodRepository.findAll()).thenReturn(Collections.emptyList());
        service.add(request(d(8, 1), d(8, 31)));
        verify(freePeriodRepository, times(2)).save(any());
    }

    // ---------------------------------------------------------------- 기존 검증과 지난 기간

    @Test
    @DisplayName("종료일이 시작일보다 빠르면 INVALID_INPUT이고 저장하지 않는다")
    void endBeforeStart() {
        assertBusiness(catchThrowable(() -> service.add(request(d(6, 30), d(6, 1)))), "INVALID_INPUT");
        verify(freePeriodRepository, never()).save(any());
    }

    @Test
    @DisplayName("종료일이 오늘보다 이전이면 INVALID_INPUT이다 (어제까지 끝난 기간)")
    void pastPeriodRejected() {
        assertBusiness(catchThrowable(() -> service.add(request(d(5, 1), d(5, 19)))), "INVALID_INPUT");
        verify(freePeriodRepository, never()).save(any());
    }

    @Test
    @DisplayName("종료일이 오늘이면 허용한다 (경계)")
    void endToday_allowed() {
        when(freePeriodRepository.findAll()).thenReturn(Collections.emptyList());
        assertThat(service.add(request(d(5, 10), d(5, 20))).getEndDate()).isEqualTo(d(5, 20));
    }

    @Test
    @DisplayName("시작일이 지났고 종료일이 오늘 이후인 진행 중 기간은 허용한다")
    void inProgress_allowed() {
        when(freePeriodRepository.findAll()).thenReturn(Collections.emptyList());
        assertThat(service.add(request(d(5, 1), d(5, 25))).getStartDate()).isEqualTo(d(5, 1));
    }

    @Test
    @DisplayName("오늘의 기준은 시계의 시간대(서울)이다: UTC로는 어제여도 서울에서 5/20이면 5/20이 종료일인 기간이 허용된다")
    void todayUsesSeoulZone() {
        // 2026-05-19T16:30Z = 서울 2026-05-20 01:30
        Clock lateUtc = Clock.fixed(Instant.parse("2026-05-19T16:30:00Z"), SEOUL);
        FreePeriodService s = new FreePeriodService(freePeriodRepository, lateUtc);
        when(freePeriodRepository.findAll()).thenReturn(Collections.emptyList());
        assertThat(s.add(request(d(5, 20), d(5, 20))).getStartDate()).isEqualTo(d(5, 20));
        assertBusiness(catchThrowable(() -> s.add(request(d(5, 19), d(5, 19)))), "INVALID_INPUT");
    }

    // ---------------------------------------------------------------- 수정

    @Test
    @DisplayName("수정: 없는 id는 RESOURCE_NOT_FOUND이다")
    void update_notFound() {
        when(freePeriodRepository.findById(9L)).thenReturn(Optional.empty());
        assertBusiness(catchThrowable(() -> service.update(9L, request(d(8, 1), d(8, 5)))), "RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("수정: 값이 바뀌고 응답이 목록 항목과 같은 모양이다")
    void update_success() {
        FreePeriod target = existing(1, d(6, 10), d(6, 20));
        when(freePeriodRepository.findById(1L)).thenReturn(Optional.of(target));
        when(freePeriodRepository.findAll()).thenReturn(List.of(target));

        FreePeriodResponse r = service.update(1L, request(d(6, 12), d(6, 25)));

        assertThat(r.getId()).isEqualTo(1L);
        assertThat(r.getStartDate()).isEqualTo(d(6, 12));
        assertThat(r.getEndDate()).isEqualTo(d(6, 25));
        assertThat(target.getStartDate()).isEqualTo(d(6, 12));
    }

    @Test
    @DisplayName("수정: 자기 자신과는 겹침으로 보지 않는다 (같은 값 그대로, 늘리기)")
    void update_selfExcluded() {
        FreePeriod target = existing(1, d(6, 10), d(6, 20));
        when(freePeriodRepository.findById(1L)).thenReturn(Optional.of(target));
        when(freePeriodRepository.findAll()).thenReturn(List.of(target));
        service.update(1L, request(d(6, 10), d(6, 20)));
        service.update(1L, request(d(6, 1), d(6, 30)));
        assertThat(target.getEndDate()).isEqualTo(d(6, 30));
    }

    @Test
    @DisplayName("수정: 다른 기간과 겹치면 OVERLAPPING_PERIOD이고 값이 바뀌지 않는다")
    void update_overlapsOther() {
        FreePeriod target = existing(1, d(6, 10), d(6, 20));
        FreePeriod other = existing(2, d(7, 1), d(7, 10));
        when(freePeriodRepository.findById(1L)).thenReturn(Optional.of(target));
        when(freePeriodRepository.findAll()).thenReturn(List.of(target, other));

        assertBusiness(catchThrowable(() -> service.update(1L, request(d(6, 15), d(7, 1)))), "OVERLAPPING_PERIOD");
        assertThat(target.getEndDate()).isEqualTo(d(6, 20));
    }

    @Test
    @DisplayName("수정: 이미 끝난 기간으로 바꾸는 것은 INVALID_INPUT이다")
    void update_pastRejected() {
        FreePeriod target = existing(1, d(6, 10), d(6, 20));
        when(freePeriodRepository.findById(1L)).thenReturn(Optional.of(target));
        when(freePeriodRepository.findAll()).thenReturn(List.of(target));
        assertBusiness(catchThrowable(() -> service.update(1L, request(d(5, 1), d(5, 10)))), "INVALID_INPUT");
        assertThat(target.getStartDate()).isEqualTo(d(6, 10));
    }

    @Test
    @DisplayName("수정: 종료일이 시작일보다 빠르면 INVALID_INPUT이다")
    void update_endBeforeStart() {
        FreePeriod target = existing(1, d(6, 10), d(6, 20));
        when(freePeriodRepository.findById(1L)).thenReturn(Optional.of(target));
        assertBusiness(catchThrowable(() -> service.update(1L, request(d(7, 5), d(7, 1)))), "INVALID_INPUT");
    }

    // ---------------------------------------------------------------- 삭제

    @Test
    @DisplayName("삭제: 없는 id는 RESOURCE_NOT_FOUND, 있으면 지운다")
    void delete() {
        when(freePeriodRepository.existsById(1L)).thenReturn(true);
        when(freePeriodRepository.existsById(2L)).thenReturn(false);
        service.delete(1L);
        verify(freePeriodRepository).deleteById(1L);
        assertBusiness(catchThrowable(() -> service.delete(2L)), "RESOURCE_NOT_FOUND");
    }
}
