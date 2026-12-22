package com.smash.api.semester;

import com.smash.common.exception.BusinessException;
import com.smash.domain.semester.Semester;
import com.smash.domain.semester.SemesterRepository;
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
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * 학기: 검증 순서(종강일 < 시작일 → 종강일 < 오늘 → 겹침), 지난 학기 수정과 삭제 거절, current와 next, 활동일 판정.
 * 시계는 2026-05-20(한국 시간 정오)로 고정한다.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class SemesterServiceTest {

    static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");
    static final Clock CLOCK = Clock.fixed(
            LocalDate.of(2026, 5, 20).atTime(12, 0).atZone(SEOUL).toInstant(), SEOUL);

    @Mock
    private SemesterRepository semesterRepository;

    private SemesterService service;

    @BeforeEach
    void setUp() {
        service = new SemesterService(semesterRepository, CLOCK);
        when(semesterRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
        when(semesterRepository.findAll()).thenReturn(List.of());
    }

    private static LocalDate d(int m, int day) {
        return LocalDate.of(2026, m, day);
    }

    private static SemesterRequest request(LocalDate s, LocalDate e) {
        SemesterRequest r = new SemesterRequest();
        r.setStartDate(s);
        r.setEndDate(e);
        return r;
    }

    private Semester existing(long id, LocalDate s, LocalDate e) {
        Semester x = Semester.builder().startDate(s).endDate(e).build();
        ReflectionTestUtils.setField(x, "id", id);
        return x;
    }

    private void given(Semester... all) {
        when(semesterRepository.findAll()).thenReturn(List.of(all));
        for (Semester x : all) {
            when(semesterRepository.findById(x.getId())).thenReturn(Optional.of(x));
        }
    }

    private static void assertCode(Throwable thrown, String code) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo(code);
    }

    // ---------------------------------------------------------------- 추가 검증

    @Test
    @DisplayName("추가: 종강일이 시작일보다 빠르면 INVALID_INPUT이고 저장하지 않는다")
    void add_endBeforeStart_rejected() {
        Throwable t = catchThrowable(() -> service.add(request(d(9, 10), d(9, 9))));

        assertCode(t, "INVALID_INPUT");
        verify(semesterRepository, never()).save(any());
    }

    @Test
    @DisplayName("추가: 종강일이 오늘보다 앞이면 INVALID_INPUT (순서 오류보다 먼저 걸리지 않는다)")
    void add_endBeforeToday_rejected() {
        Throwable t = catchThrowable(() -> service.add(request(d(3, 2), d(5, 19))));

        assertCode(t, "INVALID_INPUT");
        verify(semesterRepository, never()).save(any());
    }

    @Test
    @DisplayName("추가: 종강일이 오늘이면 허용 (오늘 경계)")
    void add_endIsToday_allowed() {
        SemesterResponse res = service.add(request(d(3, 2), d(5, 20)));

        assertThat(res.getEndDate()).isEqualTo(d(5, 20));
        assertThat(res.getStatus()).isEqualTo(SemesterStatus.ONGOING);
    }

    @Test
    @DisplayName("추가: 시작일이 지났어도 종강일이 오늘 이후면 진행 중으로 허용")
    void add_ongoing_allowed() {
        SemesterResponse res = service.add(request(d(3, 2), d(6, 18)));

        assertThat(res.getStatus()).isEqualTo(SemesterStatus.ONGOING);
        verify(semesterRepository).save(any());
    }

    @Test
    @DisplayName("추가: 시작 전 학기는 UPCOMING")
    void add_upcoming() {
        SemesterResponse res = service.add(request(d(9, 2), d(12, 16)));

        assertThat(res.getStatus()).isEqualTo(SemesterStatus.UPCOMING);
    }

    @Test
    @DisplayName("추가: 순서 오류와 지난 종강일이 같이 있으면 순서 오류가 먼저다 (둘 다 INVALID_INPUT)")
    void add_orderErrorWins() {
        Throwable t = catchThrowable(() -> service.add(request(d(4, 10), d(4, 1))));

        assertCode(t, "INVALID_INPUT");
        assertThat(t.getMessage()).contains("시작일보다");
    }

    // ---------------------------------------------------------------- 겹침

    @Test
    @DisplayName("겹침: 새 기간이 기존 안에서 시작하면 거절 (옛 식이 놓치던 경우)")
    void overlap_newStartsInsideExisting_rejected() {
        given(existing(1, d(9, 2), d(12, 16)));

        Throwable t = catchThrowable(() -> service.add(request(d(10, 1), d(12, 30))));

        assertCode(t, "OVERLAPPING_PERIOD");
        verify(semesterRepository, never()).save(any());
    }

    @Test
    @DisplayName("겹침: 새 기간이 기존을 통째로 감싸면 거절")
    void overlap_newWrapsExisting_rejected() {
        given(existing(1, d(9, 10), d(9, 20)));

        assertCode(catchThrowable(() -> service.add(request(d(9, 2), d(12, 16)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹침: 새 기간이 기존 안에 통째로 들어가도 거절")
    void overlap_newInsideExisting_rejected() {
        given(existing(1, d(9, 2), d(12, 16)));

        assertCode(catchThrowable(() -> service.add(request(d(10, 1), d(10, 10)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹침: 하루만 맞닿아도 거절 (새 시작일 = 기존 종강일, 새 종강일 = 기존 시작일)")
    void overlap_touchingOneDay_rejected() {
        given(existing(1, d(9, 2), d(12, 16)));

        assertCode(catchThrowable(() -> service.add(request(d(12, 16), d(12, 30)))), "OVERLAPPING_PERIOD");
        assertCode(catchThrowable(() -> service.add(request(d(8, 1), d(9, 2)))), "OVERLAPPING_PERIOD");
    }

    @Test
    @DisplayName("겹침 없음: 하루 간격이면 허용 (종강 다음 날 시작, 시작 전날 종강)")
    void overlap_adjacentWithGap_allowed() {
        given(existing(1, d(9, 2), d(12, 16)));

        service.add(request(d(12, 17), d(12, 30)));
        service.add(request(d(8, 1), d(9, 1)));

        verify(semesterRepository, org.mockito.Mockito.times(2)).save(any());
    }

    // ---------------------------------------------------------------- 수정

    @Test
    @DisplayName("수정: 자기 자신과는 겹치지 않는다 (같은 기간으로 저장, 끝만 늘리기)")
    void update_excludesSelf() {
        Semester self = existing(1, d(9, 2), d(12, 16));
        given(self);

        SemesterResponse res = service.update(1L, request(d(9, 2), d(12, 20)));

        assertThat(res.getEndDate()).isEqualTo(d(12, 20));
        assertThat(self.getEndDate()).isEqualTo(d(12, 20));
    }

    @Test
    @DisplayName("수정: 다른 학기와 겹치면 OVERLAPPING_PERIOD이고 값은 그대로다")
    void update_overlapOther_rejected() {
        Semester a = existing(1, d(9, 2), d(12, 16));
        Semester b = existing(2, d(12, 20), d(12, 30));
        given(a, b);

        Throwable t = catchThrowable(() -> service.update(1L, request(d(9, 2), d(12, 22))));

        assertCode(t, "OVERLAPPING_PERIOD");
        assertThat(a.getEndDate()).isEqualTo(d(12, 16));
    }

    @Test
    @DisplayName("수정: 없는 id는 RESOURCE_NOT_FOUND")
    void update_notFound() {
        assertCode(catchThrowable(() -> service.update(99L, request(d(9, 2), d(12, 16)))), "RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("수정: 종강일이 오늘 이전으로 가는 수정은 INVALID_INPUT")
    void update_endBeforeToday_rejected() {
        Semester ongoing = existing(1, d(3, 2), d(6, 18));
        given(ongoing);

        Throwable t = catchThrowable(() -> service.update(1L, request(d(3, 2), d(5, 19))));

        assertCode(t, "INVALID_INPUT");
        assertThat(ongoing.getEndDate()).isEqualTo(d(6, 18));
    }

    @Test
    @DisplayName("수정: 종강일이 시작일보다 빠르면 INVALID_INPUT")
    void update_endBeforeStart_rejected() {
        given(existing(1, d(9, 2), d(12, 16)));

        assertCode(catchThrowable(() -> service.update(1L, request(d(9, 10), d(9, 9)))), "INVALID_INPUT");
    }

    @Test
    @DisplayName("수정: 진행 중인 학기는 수정할 수 있다")
    void update_ongoing_allowed() {
        Semester ongoing = existing(1, d(3, 2), d(6, 18));
        given(ongoing);

        service.update(1L, request(d(3, 2), d(6, 25)));

        assertThat(ongoing.getEndDate()).isEqualTo(d(6, 25));
    }

    @Test
    @DisplayName("수정: 종강일이 오늘인 학기는 아직 끝난 것이 아니라서 수정할 수 있다 (경계)")
    void update_endsToday_allowed() {
        Semester endsToday = existing(1, d(3, 2), d(5, 20));
        given(endsToday);

        service.update(1L, request(d(3, 2), d(5, 25)));

        assertThat(endsToday.getEndDate()).isEqualTo(d(5, 25));
    }

    @Test
    @DisplayName("수정: 이미 끝난 학기(종강일 < 오늘)는 INVALID_INPUT이고 값은 그대로다")
    void update_ended_rejected() {
        Semester ended = existing(1, d(3, 2), d(5, 19));
        given(ended);

        Throwable t = catchThrowable(() -> service.update(1L, request(d(3, 2), d(7, 1))));

        assertCode(t, "INVALID_INPUT");
        assertThat(t.getMessage()).contains("수정");
        assertThat(ended.getEndDate()).isEqualTo(d(5, 19));
    }

    // ---------------------------------------------------------------- 삭제

    @Test
    @DisplayName("삭제: 없는 id는 RESOURCE_NOT_FOUND")
    void delete_notFound() {
        assertCode(catchThrowable(() -> service.delete(99L)), "RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("삭제: 이미 끝난 학기는 INVALID_INPUT이고 지우지 않는다")
    void delete_ended_rejected() {
        given(existing(1, d(3, 2), d(5, 19)));

        Throwable t = catchThrowable(() -> service.delete(1L));

        assertCode(t, "INVALID_INPUT");
        assertThat(t.getMessage()).contains("삭제");
        verify(semesterRepository, never()).delete(any());
    }

    @Test
    @DisplayName("삭제: 진행 중인 학기와 시작 전 학기는 지울 수 있다")
    void delete_ongoingAndUpcoming_allowed() {
        Semester ongoing = existing(1, d(3, 2), d(6, 18));
        Semester upcoming = existing(2, d(9, 2), d(12, 16));
        given(ongoing, upcoming);

        service.delete(1L);
        service.delete(2L);

        verify(semesterRepository).delete(ongoing);
        verify(semesterRepository).delete(upcoming);
    }

    // ---------------------------------------------------------------- 목록

    @Test
    @DisplayName("목록: 시작일 오름차순이고 서버 오늘 기준 상태가 붙는다")
    void getAll_sortedWithStatus() {
        given(existing(3, d(9, 2), d(12, 16)), existing(1, d(1, 5), d(5, 19)), existing(2, d(5, 20), d(6, 18)));

        List<SemesterResponse> all = service.getAll();

        assertThat(all).extracting(SemesterResponse::getId).containsExactly(1L, 2L, 3L);
        assertThat(all).extracting(SemesterResponse::getStatus)
                .containsExactly(SemesterStatus.ENDED, SemesterStatus.ONGOING, SemesterStatus.UPCOMING);
    }

    // ---------------------------------------------------------------- current / next

    @Test
    @DisplayName("current: 학기가 하나도 없으면 registered=false, inSemester=true, current와 next는 null")
    void current_none() {
        SemesterCurrentResponse res = service.getCurrent();

        assertThat(res.isRegistered()).isFalse();
        assertThat(res.isInSemester()).isTrue();
        assertThat(res.getCurrent()).isNull();
        assertThat(res.getNext()).isNull();
        assertThat(res.getToday()).isEqualTo(d(5, 20));
    }

    @Test
    @DisplayName("current: 학기 중이면 current가 채워지고 next는 다음 학기")
    void current_inside() {
        given(existing(1, d(3, 2), d(6, 18)), existing(2, d(9, 2), d(12, 16)));

        SemesterCurrentResponse res = service.getCurrent();

        assertThat(res.isRegistered()).isTrue();
        assertThat(res.isInSemester()).isTrue();
        assertThat(res.getCurrent().getStartDate()).isEqualTo(d(3, 2));
        assertThat(res.getCurrent().getEndDate()).isEqualTo(d(6, 18));
        assertThat(res.getNext().getStartDate()).isEqualTo(d(9, 2));
    }

    @Test
    @DisplayName("current: 방학(학기 사이)이면 inSemester=false, current=null, next=다음 학기")
    void current_vacationBetween() {
        given(existing(1, d(1, 5), d(5, 19)), existing(2, d(9, 2), d(12, 16)));

        SemesterCurrentResponse res = service.getCurrent();

        assertThat(res.isRegistered()).isTrue();
        assertThat(res.isInSemester()).isFalse();
        assertThat(res.getCurrent()).isNull();
        assertThat(res.getNext().getStartDate()).isEqualTo(d(9, 2));
        assertThat(res.getNext().getEndDate()).isEqualTo(d(12, 16));
    }

    @Test
    @DisplayName("current: 마지막 학기가 끝났으면 inSemester=false, next=null")
    void current_afterLast() {
        given(existing(1, d(1, 5), d(5, 19)));

        SemesterCurrentResponse res = service.getCurrent();

        assertThat(res.isInSemester()).isFalse();
        assertThat(res.getCurrent()).isNull();
        assertThat(res.getNext()).isNull();
    }

    @Test
    @DisplayName("current: 시작 당일은 학기 안이고 next는 그 학기가 아니라 그다음 학기다")
    void current_startDay() {
        given(existing(1, d(5, 20), d(6, 18)), existing(2, d(9, 2), d(12, 16)));

        SemesterCurrentResponse res = service.getCurrent();

        assertThat(res.isInSemester()).isTrue();
        assertThat(res.getCurrent().getStartDate()).isEqualTo(d(5, 20));
        assertThat(res.getNext().getStartDate()).isEqualTo(d(9, 2));
    }

    @Test
    @DisplayName("current: 종강 당일은 아직 학기 안이다")
    void current_endDay() {
        given(existing(1, d(3, 2), d(5, 20)));

        SemesterCurrentResponse res = service.getCurrent();

        assertThat(res.isInSemester()).isTrue();
        assertThat(res.getCurrent().getEndDate()).isEqualTo(d(5, 20));
        assertThat(res.getNext()).isNull();
    }

    @Test
    @DisplayName("current: 종강 다음 날은 방학")
    void current_dayAfterEnd() {
        given(existing(1, d(3, 2), d(5, 19)), existing(2, d(5, 22), d(6, 30)));

        SemesterCurrentResponse res = service.getCurrent();

        assertThat(res.isInSemester()).isFalse();
        assertThat(res.getNext().getStartDate()).isEqualTo(d(5, 22));
    }

    @Test
    @DisplayName("current: 시작 전 학기만 있으면 inSemester=false, next=그 학기")
    void current_onlyUpcoming() {
        given(existing(1, d(9, 2), d(12, 16)));

        SemesterCurrentResponse res = service.getCurrent();

        assertThat(res.isInSemester()).isFalse();
        assertThat(res.getNext().getStartDate()).isEqualTo(d(9, 2));
    }

    @Test
    @DisplayName("current: next는 가장 먼저 시작하는 학기 (목록 순서와 무관)")
    void current_nextIsEarliest() {
        given(existing(2, d(12, 1), d(12, 30)), existing(1, d(9, 2), d(11, 20)));

        SemesterCurrentResponse res = service.getCurrent();

        assertThat(res.getNext().getStartDate()).isEqualTo(d(9, 2));
    }

    // ---------------------------------------------------------------- 활동일 판정

    @Test
    @DisplayName("활동일: 학기가 하나도 없으면 어느 날이든 true (지금 동작 유지)")
    void isActivityDay_noSemester_alwaysTrue() {
        assertThat(service.isActivityDay(d(7, 1))).isTrue();
        assertThat(service.isActivityDay(LocalDate.of(2030, 1, 1))).isTrue();
    }

    @Test
    @DisplayName("활동일: 학기가 있으면 양 끝 포함으로 학기 안만 true")
    void isActivityDay_withSemester() {
        given(existing(1, d(9, 2), d(12, 16)));

        assertThat(service.isActivityDay(d(9, 2))).isTrue();   // 시작 당일
        assertThat(service.isActivityDay(d(12, 16))).isTrue(); // 종강 당일
        assertThat(service.isActivityDay(d(9, 1))).isFalse();  // 시작 전날
        assertThat(service.isActivityDay(d(12, 17))).isFalse(); // 종강 다음 날
    }

    @Test
    @DisplayName("활동일: 학기 사이 방학은 false, 어느 학기에든 속하면 true")
    void isActivityDay_gapBetweenSemesters() {
        given(existing(1, d(3, 2), d(6, 17)), existing(2, d(9, 2), d(12, 16)));

        assertThat(service.isActivityDay(d(7, 1))).isFalse();
        assertThat(service.isActivityDay(d(6, 17))).isTrue();
        assertThat(service.isActivityDay(d(9, 2))).isTrue();
    }

    @Test
    @DisplayName("활동일: 마지막 학기가 끝난 뒤는 false")
    void isActivityDay_afterLastSemester() {
        given(existing(1, d(9, 2), d(12, 16)));

        assertThat(service.isActivityDay(LocalDate.of(2027, 1, 4))).isFalse();
    }

    @Test
    @DisplayName("활동일 규칙: 한 번 조회한 학기로 여러 날짜를 판정한다 (날짜마다 조회하지 않는다)")
    void activityDayRule_queriesOnce() {
        given(existing(1, d(9, 2), d(12, 16)));

        var rule = service.activityDayRule();
        for (int day = 1; day <= 30; day++) {
            rule.test(d(11, day));
        }

        verify(semesterRepository, org.mockito.Mockito.times(1)).findAll();
    }
}
