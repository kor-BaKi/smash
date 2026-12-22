package com.smash.scheduler;

import com.smash.api.semester.SemesterService;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.activity.ActivityScheduleRepository;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.activity.CreatedBy;
import com.smash.domain.activity.FreePeriod;
import com.smash.domain.activity.FreePeriodRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.semester.Semester;
import com.smash.domain.semester.SemesterRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * 활동 생성(createActivitiesFor)과 학기: 학기 안이거나 학기가 하나도 없을 때만 만들고, 자유활동 판정은 그대로다.
 * 수요일 1-3시 조와 활성 수요일 일정으로 둔다 (2026-09-02, 12-16, 12-23은 수요일).
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class ActivitySchedulerSemesterTest {

    @Mock ActivityScheduleRepository scheduleRepository;
    @Mock ActivityRepository activityRepository;
    @Mock GroupRepository groupRepository;
    @Mock FreePeriodRepository freePeriodRepository;
    @Mock SemesterRepository semesterRepository;

    ActivityScheduler scheduler;
    Group wed;

    @BeforeEach
    void setUp() {
        scheduler = new ActivityScheduler(scheduleRepository, activityRepository, groupRepository,
                freePeriodRepository, null, null, null, new SemesterService(semesterRepository));

        wed = Group.builder().dayOfWeek(DayOfWeek.WED).timeSlot(TimeSlot.SLOT_13_15).build();
        ActivitySchedule wedSchedule = ActivitySchedule.builder()
                .dayOfWeek(DayOfWeek.WED).timeSlot(TimeSlot.SLOT_13_15).isActive(true).build();
        ActivitySchedule monOff = ActivitySchedule.builder()
                .dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_13_15).isActive(false).build();

        when(scheduleRepository.findAllOrderByDayOfWeek()).thenReturn(List.of(wedSchedule, monOff));
        when(groupRepository.findByDayOfWeekAndTimeSlot(DayOfWeek.WED, TimeSlot.SLOT_13_15))
                .thenReturn(Optional.of(wed));
        when(activityRepository.findByGroupAndActivityDate(any(), any())).thenReturn(Optional.empty());
        when(activityRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
        when(freePeriodRepository.findAll()).thenReturn(List.of());
        when(semesterRepository.findAll()).thenReturn(List.of());
    }

    private static LocalDate d(int m, int day) {
        return LocalDate.of(2026, m, day);
    }

    private void semesters(LocalDate... startEndPairs) {
        java.util.ArrayList<Semester> list = new java.util.ArrayList<>();
        for (int i = 0; i < startEndPairs.length; i += 2) {
            list.add(Semester.builder().startDate(startEndPairs[i]).endDate(startEndPairs[i + 1]).build());
        }
        when(semesterRepository.findAll()).thenReturn(list);
    }

    private Activity created() {
        ArgumentCaptor<Activity> captor = ArgumentCaptor.forClass(Activity.class);
        verify(activityRepository).save(captor.capture());
        return captor.getValue();
    }

    @Test
    @DisplayName("학기 0개: 지금 동작 그대로 어느 수요일이든 활동을 만든다 (AUTO, REGULAR)")
    void noSemester_createsAsBefore() {
        scheduler.createActivitiesFor(d(7, 1));

        Activity a = created();
        assertThat(a.getActivityDate()).isEqualTo(d(7, 1));
        assertThat(a.getActivityType()).isEqualTo(ActivityType.REGULAR);
        assertThat(a.getCreatedBy()).isEqualTo(CreatedBy.AUTO);
    }

    @Test
    @DisplayName("학기 안: 활동을 만든다")
    void insideSemester_creates() {
        semesters(d(9, 2), d(12, 16));

        scheduler.createActivitiesFor(d(10, 14));

        assertThat(created().getActivityDate()).isEqualTo(d(10, 14));
    }

    @Test
    @DisplayName("시작일 당일(수요일)에 만든다")
    void startDay_creates() {
        semesters(d(9, 2), d(12, 16));

        scheduler.createActivitiesFor(d(9, 2));

        assertThat(created().getActivityDate()).isEqualTo(d(9, 2));
    }

    @Test
    @DisplayName("종강일 당일(수요일)에 만든다")
    void endDay_creates() {
        semesters(d(9, 2), d(12, 16));

        scheduler.createActivitiesFor(d(12, 16));

        assertThat(created().getActivityDate()).isEqualTo(d(12, 16));
    }

    @Test
    @DisplayName("종강 다음 날 이후(다음 수요일)에는 만들지 않는다")
    void afterEnd_doesNotCreate() {
        semesters(d(9, 2), d(12, 16));

        scheduler.createActivitiesFor(d(12, 23));

        verify(activityRepository, never()).save(any());
    }

    @Test
    @DisplayName("종강 다음 날 자체도 만들지 않는다 (종강일이 수요일, 다음 날은 목요일 일정으로 확인)")
    void dayAfterEnd_doesNotCreate() {
        semesters(d(12, 15), d(12, 16)); // 하루 이틀짜리 학기
        ActivitySchedule thu = ActivitySchedule.builder()
                .dayOfWeek(DayOfWeek.THU).timeSlot(TimeSlot.SLOT_13_15).isActive(true).build();
        Group thuGroup = Group.builder().dayOfWeek(DayOfWeek.THU).timeSlot(TimeSlot.SLOT_13_15).build();
        when(scheduleRepository.findAllOrderByDayOfWeek()).thenReturn(List.of(thu));
        when(groupRepository.findByDayOfWeekAndTimeSlot(DayOfWeek.THU, TimeSlot.SLOT_13_15))
                .thenReturn(Optional.of(thuGroup));

        scheduler.createActivitiesFor(d(12, 17)); // 목요일, 종강 다음 날

        verify(activityRepository, never()).save(any());
    }

    @Test
    @DisplayName("시작일 전날(방학)에는 만들지 않는다")
    void beforeStart_doesNotCreate() {
        semesters(d(9, 2), d(12, 16));

        scheduler.createActivitiesFor(d(8, 26));

        verify(activityRepository, never()).save(any());
    }

    @Test
    @DisplayName("학기 사이 빈 기간(방학)에는 만들지 않는다")
    void gapBetweenSemesters_doesNotCreate() {
        semesters(d(3, 4), d(6, 17), d(9, 2), d(12, 16));

        scheduler.createActivitiesFor(d(7, 1));

        verify(activityRepository, never()).save(any());
    }

    @Test
    @DisplayName("두 번째 학기 안에서는 만든다")
    void secondSemester_creates() {
        semesters(d(3, 4), d(6, 17), d(9, 2), d(12, 16));

        scheduler.createActivitiesFor(d(9, 9));

        assertThat(created().getActivityDate()).isEqualTo(d(9, 9));
    }

    @Test
    @DisplayName("주말에는 학기 안이어도 만들 활동이 없다 (오류가 아니다)")
    void weekend_nothingToCreate() {
        semesters(d(9, 1), d(12, 16));

        scheduler.createActivitiesFor(d(9, 5)); // 토요일

        verify(activityRepository, never()).save(any());
    }

    @Test
    @DisplayName("그 요일의 활성 일정이 없으면 만들지 않는다 (월요일 일정은 꺼져 있다)")
    void inactiveScheduleDay_nothingToCreate() {
        semesters(d(9, 1), d(12, 16));

        scheduler.createActivitiesFor(d(9, 7)); // 월요일

        verify(activityRepository, never()).save(any());
    }

    @Test
    @DisplayName("자유활동 기간과 겹치는 학기 안의 날은 FREE로 만든다 (자유활동 판정은 그대로)")
    void insideSemester_freePeriod_createsFree() {
        semesters(d(9, 2), d(12, 16));
        FreePeriod free = FreePeriod.builder().startDate(d(10, 1)).endDate(d(10, 31)).build();
        when(freePeriodRepository.findAll()).thenReturn(List.of(free));

        scheduler.createActivitiesFor(d(10, 14));

        assertThat(created().getActivityType()).isEqualTo(ActivityType.FREE);
    }

    @Test
    @DisplayName("학기 밖이면 자유활동 기간이어도 만들지 않는다")
    void outsideSemester_freePeriod_doesNotCreate() {
        semesters(d(9, 2), d(12, 16));
        FreePeriod free = FreePeriod.builder().startDate(d(12, 20)).endDate(d(12, 31)).build();
        when(freePeriodRepository.findAll()).thenReturn(List.of(free));

        scheduler.createActivitiesFor(d(12, 23));

        verify(activityRepository, never()).save(any());
    }

    @Test
    @DisplayName("이미 있는 활동은 건너뛴다 (학기 저장 직후 호출과 크론이 겹쳐도 중복 없음)")
    void alreadyExists_skipped() {
        semesters(d(9, 2), d(12, 16));
        Activity existing = Activity.builder().group(wed).activityDate(d(10, 14))
                .activityType(ActivityType.REGULAR).createdBy(CreatedBy.AUTO).build();
        when(activityRepository.findByGroupAndActivityDate(wed, d(10, 14))).thenReturn(Optional.of(existing));

        scheduler.createActivitiesFor(d(10, 14));
        scheduler.createActivitiesFor(d(10, 14));

        verify(activityRepository, never()).save(any());
    }

    @Test
    @DisplayName("서버 시작과 자정 크론은 오늘 날짜로 같은 판정(학기)을 거친다 (학기 저장소를 조회한다)")
    void startupAndCron_consultSemesters() {
        scheduler.runOnStartup();
        verify(semesterRepository, org.mockito.Mockito.times(1)).findAll();

        scheduler.createTodayActivities();
        verify(semesterRepository, org.mockito.Mockito.times(2)).findAll();
    }

    @Test
    @DisplayName("서버 시작과 자정 크론은 오늘이 학기 밖이면 아무것도 만들지 않는다")
    void startupAndCron_outsideSemester_createNothing() {
        LocalDate today = LocalDate.now();
        semesters(today.plusDays(30), today.plusDays(120)); // 오늘은 시작 전

        scheduler.runOnStartup();
        scheduler.createTodayActivities();

        verify(activityRepository, never()).save(any());
    }
}
