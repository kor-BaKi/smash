package com.smash.api.semester;

import com.smash.common.exception.BusinessException;
import com.smash.scheduler.ActivityScheduler;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InOrder;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;

import java.time.Clock;
import java.time.LocalDate;
import java.time.ZoneId;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * 학기 저장 직후 오늘 활동 만들기: 오늘이 범위 안일 때만, 저장이 끝난 뒤에 부르고, 생성 실패가 저장과 응답에 영향을 주지 않는다.
 * 시계는 2026-09-02(수요일, 한국 시간 정오)로 고정한다.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class SemesterFacadeTest {

    static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");
    static final LocalDate TODAY = LocalDate.of(2026, 9, 2);
    static final Clock CLOCK = Clock.fixed(TODAY.atTime(12, 0).atZone(SEOUL).toInstant(), SEOUL);

    @Mock SemesterService semesterService;
    @Mock ActivityScheduler activityScheduler;

    SemesterFacade facade;

    @BeforeEach
    void setUp() {
        facade = new SemesterFacade(semesterService, activityScheduler, CLOCK);
    }

    private static SemesterResponse saved(LocalDate start, LocalDate end) {
        return SemesterResponse.builder().id(1L).startDate(start).endDate(end).status(SemesterStatus.ONGOING).build();
    }

    private static SemesterRequest request() {
        SemesterRequest r = new SemesterRequest();
        r.setStartDate(TODAY);
        r.setEndDate(TODAY.plusDays(90));
        return r;
    }

    @Test
    @DisplayName("추가: 오늘이 범위 안이면 저장이 끝난 뒤에 오늘 활동을 한 번 만든다")
    void add_todayInside_createsAfterSave() {
        when(semesterService.add(any())).thenReturn(saved(TODAY.minusDays(3), TODAY.plusDays(90)));

        SemesterResponse res = facade.add(request());

        assertThat(res.getId()).isEqualTo(1L);
        InOrder order = inOrder(semesterService, activityScheduler);
        order.verify(semesterService).add(any());
        order.verify(activityScheduler).createActivitiesFor(TODAY);
    }

    @Test
    @DisplayName("추가: 시작일이 오늘이거나 종강일이 오늘이어도(양 끝 포함) 만든다")
    void add_todayIsEdge_creates() {
        when(semesterService.add(any())).thenReturn(saved(TODAY, TODAY.plusDays(90)));
        facade.add(request());

        when(semesterService.add(any())).thenReturn(saved(TODAY.minusDays(90), TODAY));
        facade.add(request());

        verify(activityScheduler, org.mockito.Mockito.times(2)).createActivitiesFor(TODAY);
    }

    @Test
    @DisplayName("추가: 오늘이 범위 밖이면(시작 전, 종강 뒤) 만들지 않는다")
    void add_todayOutside_doesNotCreate() {
        when(semesterService.add(any())).thenReturn(saved(TODAY.plusDays(1), TODAY.plusDays(90)));
        facade.add(request());

        when(semesterService.add(any())).thenReturn(saved(TODAY.minusDays(90), TODAY.minusDays(1)));
        facade.add(request());

        verify(activityScheduler, never()).createActivitiesFor(any());
    }

    @Test
    @DisplayName("수정: 오늘이 새 범위 안이면 오늘 활동을 만든다")
    void update_todayInside_creates() {
        when(semesterService.update(any(), any())).thenReturn(saved(TODAY.minusDays(10), TODAY.plusDays(10)));

        facade.update(1L, request());

        verify(activityScheduler).createActivitiesFor(TODAY);
    }

    @Test
    @DisplayName("수정: 오늘이 새 범위 밖이면 만들지 않는다")
    void update_todayOutside_doesNotCreate() {
        when(semesterService.update(any(), any())).thenReturn(saved(TODAY.plusDays(5), TODAY.plusDays(50)));

        facade.update(1L, request());

        verify(activityScheduler, never()).createActivitiesFor(any());
    }

    @Test
    @DisplayName("삭제: 활동을 만들지 않는다")
    void delete_doesNotCreate() {
        facade.delete(1L);

        verify(semesterService).delete(1L);
        verify(activityScheduler, never()).createActivitiesFor(any());
    }

    @Test
    @DisplayName("활동 생성이 예외로 실패해도 추가는 정상 응답이다 (예외를 삼키고 로그만 남긴다)")
    void add_creationFails_stillReturnsSaved() {
        when(semesterService.add(any())).thenReturn(saved(TODAY, TODAY.plusDays(90)));
        doThrow(new RuntimeException("unique 제약 위반")).when(activityScheduler).createActivitiesFor(any());

        SemesterResponse res = facade.add(request());

        assertThat(res.getId()).isEqualTo(1L);
        verify(semesterService).add(any()); // 저장은 한 번만, 되돌리거나 다시 하지 않는다
    }

    @Test
    @DisplayName("활동 생성이 예외로 실패해도 수정은 정상 응답이다")
    void update_creationFails_stillReturnsSaved() {
        when(semesterService.update(any(), any())).thenReturn(saved(TODAY, TODAY.plusDays(90)));
        doThrow(new RuntimeException("실패")).when(activityScheduler).createActivitiesFor(any());

        assertThat(facade.update(1L, request()).getId()).isEqualTo(1L);
    }

    @Test
    @DisplayName("저장이 검증 오류로 실패하면 활동을 만들지 않고 오류가 그대로 나간다")
    void add_saveFails_noCreation() {
        when(semesterService.add(any())).thenThrow(new BusinessException("OVERLAPPING_PERIOD", "겹침"));

        Throwable t = catchThrowable(() -> facade.add(request()));

        assertThat(t).isInstanceOf(BusinessException.class);
        verify(activityScheduler, never()).createActivitiesFor(any());
    }
}
