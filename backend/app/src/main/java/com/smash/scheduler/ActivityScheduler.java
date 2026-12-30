package com.smash.scheduler;

import java.util.Set;
import com.smash.api.activity.ActiveSlots;
import com.smash.api.activity.ActivityDayCalculator;
import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushData;
import com.smash.api.fcm.PushTally;
import com.smash.api.semester.SemesterService;
import com.smash.domain.activity.*;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalTime;
import java.util.List;
import jakarta.annotation.PostConstruct;

@Slf4j // Lombok이 log 변수를 자동 생성
@Component
@RequiredArgsConstructor
public class ActivityScheduler {

    private final ActivityScheduleRepository scheduleRepository;
    private final ActivityRepository activityRepository;
    private final GroupRepository groupRepository;
    private final FreePeriodRepository freePeriodRepository;
    private final UserRepository userRepository;
    private final FcmService fcmService;
    private final ParticipationRepository participationRepository;
    private final SemesterService semesterService;

    @PostConstruct
    public void runOnStartup() {
        createActivitiesFor(LocalDate.now());
    }

    // 알림
    // 매 정각마다 실행 (1시간 전 체크)
    @Scheduled(cron = "0 0 * * * *")
    @Transactional(readOnly = true)
    public void sendActivityReminderNotification() {
        sendActivityReminderNotification(LocalDate.now(), LocalTime.now());
    }

    // 기준 날짜와 시각을 받는 버전: 테스트에서 "지금"을 고정하기 위해 분리
    void sendActivityReminderNotification(LocalDate today, LocalTime now) {
        LocalTime nowHour = now.withMinute(0).withSecond(0).withNano(0);

        // 1시간 후 시작하는 활동 조회
        LocalTime targetTime = nowHour.plusHours(1);

        log.info("활동 마감 임박 알림 시작: {} {}시", today, targetTime.getHour());

        List<Activity> todayActivities = activityRepository.findByActivityDate(today);

        for (Activity activity : todayActivities) {
            if (activity.isCancelled() || activity.isVoteClosed()) continue;

            // 활동 시작 시간 확인
            TimeSlot timeSlot = activity.getGroup().getTimeSlot();
            int startHour = timeSlot == TimeSlot.SLOT_13_15 ? 13 : 15;

            if (startHour != targetTime.getHour()) continue;

            List<User> members = userRepository.findByGroupId(activity.getGroup().getId());
            // 이 날짜를 이미 이월에 쓴 부원은 정규 참여를 할 수 없으므로 보내지 않는다
            Set<Long> usedToday = Set.copyOf(participationRepository.findUserIdsWhoUsedCarryoverDate(today));

            PushTally.count("활동 마감 알림 activityId=" + activity.getId(), () -> {
                for (User user : members) {
                    if (usedToday.contains(user.getId())) continue;
                    // 한 명이 실패해도 나머지에게는 계속 보낸다
                    try {
                        boolean hasParticipated = participationRepository
                                .existsByActivityAndUser(activity, user);

                        if (!hasParticipated) {
                            fcmService.sendActivityNotificationToUser(
                                    user.getId(),
                                    "오늘 활동 마감 임박 ⏰",
                                    activity.getGroup().getLabel() + " 활동 참여 여부를 선택해주세요.",
                                    PushData.activity(activity.getId())
                            );
                        }
                    } catch (Exception e) {
                        // 예외 메시지에는 이름이나 기기 토큰이 섞일 수 있어 종류만 남긴다
                        log.warn("활동 마감 알림 전송 실패: userId={}, activityId={}, 오류={}",
                                user.getId(), activity.getId(), e.getClass().getSimpleName());
                    }
                }
            });
        }
    }

    // 매일 자정에 실행 : [초] : (0 = 0초) [분] : (0 = 0분) [시] (0 = 0시) [일] : (* = 매일) [월] : * = 매월) [요일] : (* = 매일)
    @Scheduled(cron = "0 0 0 * * 1-5")
    @Transactional
    public void createTodayActivities() {
        createActivitiesFor(LocalDate.now());
    }

    // 그 날짜의 활동을 만든다 (자정 크론, 서버 시작, 학기 저장 직후가 모두 이 메서드를 쓴다).
    // 등록된 학기가 있는데 그 날짜가 어느 학기에도 속하지 않으면(방학) 만들지 않는다. 학기가 하나도 없으면 제한하지 않는다.
    @Transactional
    public void createActivitiesFor(LocalDate date) {
        log.info("활동 자동 생성 시작: {}", date);

        if (!semesterService.isActivityDay(date)) {
            log.info("학기 밖이라 활동을 만들지 않습니다: {}", date);
            return;
        }

        // 그 날짜에 켜져 있는 시간대 (보장 횟수와 달력의 예측도 같은 판정을 쓴다)
        List<TimeSlot> slots = ActiveSlots.of(scheduleRepository.findAllOrderByDayOfWeek()).on(date);

        for (TimeSlot slot : slots) {
            // 해당 요일+시간대의 조 조회
            groupRepository.findByDayOfWeekAndTimeSlot(ActivityDayCalculator.toGroupDay(date), slot)
                    .ifPresent(group -> createActivityIfNotExists(group, date));
        }

        log.info("활동 자동 생성 완료: {}", date);
    }

    public void createActivityIfNotExists(Group group, LocalDate date) { // 활동이 없으면 생성 X
        // 이미 있으면 생성하지 않은 (중복 방지)
        if (activityRepository.findByGroupAndActivityDate(group, date).isPresent()) {
            return;
        }

        ActivityType type = resolveActivityType(date);

        Activity activity = Activity.builder()
                .group(group)
                .activityDate(date)
                .activityType(type)
                .createdBy(CreatedBy.AUTO)
                .build();

        activityRepository.save(activity);
        log.info("활동 생성: {} {} {}", group.getLabel(), date, type);
    }

    private ActivityType resolveActivityType(LocalDate date) {
        return freePeriodRepository.findAll().stream()
                .anyMatch(period -> period.contains(date))
                ? ActivityType.FREE
                : ActivityType.REGULAR;
    }

}
