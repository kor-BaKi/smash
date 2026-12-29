package com.smash.api.schedule;

import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.activity.ActivityScheduleRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import org.springframework.transaction.annotation.Transactional;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

import java.util.HashSet;
import java.util.List;
import java.util.Set;

@Service
@RequiredArgsConstructor
public class ScheduleService {  // 정규활동 일정 관리 서비스

    private final ActivityScheduleRepository scheduleRepository;
    private final GroupRepository groupRepository;

    // 임원이 설정한 활성/비활성 규칙 저장. 항목마다 갱신하고 없으면 만든다 (전체 교체가 아니다).
    // 하나라도 잘못되면(같은 요일과 시간대가 두 번, 비어 있는 항목) 아무것도 저장하지 않는다. 비어 있는 요청은 아무것도 하지 않고 성공한다
    @Transactional
    public void updateSchedule(ScheduleRequest request) {
        Set<String> seen = new HashSet<>();
        for (ScheduleRequest.ScheduleItem item : request.getSchedules()) {
            if (item == null || item.getDayOfWeek() == null
                    || item.getTimeSlot() == null || item.getIsActive() == null) {
                throw new BusinessException("INVALID_REQUEST", "요일, 시간대, 활성 여부를 모두 입력해주세요.");
            }
            if (!seen.add(key(item.getDayOfWeek(), item.getTimeSlot()))) {
                throw new BusinessException("INVALID_REQUEST", "같은 요일과 시간대가 두 번 들어 있습니다.");
            }
        }

        scheduleRepository.findAllForUpdate(); // 처음 저장이 겹쳐도 같은 규칙이 두 줄 생기지 않게 한다
        for (ScheduleRequest.ScheduleItem item : request.getSchedules()) {
            scheduleRepository.findByDayOfWeekAndTimeSlot(
                    item.getDayOfWeek(), item.getTimeSlot()
            ).ifPresentOrElse(
                    schedule -> schedule.updateActive(item.getIsActive()),
                    () -> scheduleRepository.save(
                            ActivitySchedule.builder()
                                    .dayOfWeek(item.getDayOfWeek())
                                    .timeSlot(item.getTimeSlot())
                                    .isActive(item.getIsActive())
                                    .build()
                    )
            );

        }
    }

    // 현재 설정된 규칙 조회. 조 목록은 한 번만 읽어서 항목마다 조가 있는지 맞춰 본다 (항목 수와 상관없이 쿼리가 일정하다)
    @Transactional(readOnly = true)
    public List<ScheduleResponse> getSchedules() {
        Set<String> groups = new HashSet<>();
        groupRepository.findAll().forEach(g -> groups.add(key(g.getDayOfWeek(), g.getTimeSlot())));

        return scheduleRepository.findAllOrderByDayOfWeek()
                .stream()
                .map(s -> ScheduleResponse.of(s, groups.contains(key(s.getDayOfWeek(), s.getTimeSlot()))))
                .toList();
    }

    private static String key(DayOfWeek day, TimeSlot slot) {
        return day.name() + "/" + slot.name();
    }
}
