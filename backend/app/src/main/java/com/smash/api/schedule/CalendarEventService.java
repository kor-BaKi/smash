package com.smash.api.schedule;

import com.smash.common.DoubleTap;
import com.smash.domain.user.DistinctNames;
import com.smash.common.exception.BusinessException;
import com.smash.domain.schedule.Schedule;
import com.smash.domain.schedule.ScheduleRepository;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Objects;
import java.util.Optional;

@Service
@RequiredArgsConstructor
public class CalendarEventService {

    private final ScheduleRepository scheduleRepository;
    private final UserRepository userRepository;

    // 월별 일정 조회
    @Transactional(readOnly = true)
    public List<CalendarEventResponse> getEvents(int year, int month) {
        DistinctNames names = DistinctNames.load(userRepository);
        return scheduleRepository.findByYearAndMonth(year, month)
                .stream()
                .map(schedule -> CalendarEventResponse.of(schedule, names))
                .toList();
    }

    // 일정 생성 (ADMIN)
    @Transactional
    public CalendarEventResponse create(CalendarEventRequest request, Long userId) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."
                ));

        // 단추를 두 번 눌렀으면 먼저 만든 일정을 돌려준다
        Optional<Schedule> tapped = scheduleRepository.findByCreatedByAndTitleAndDateAndCreatedAtAfter(
                        user, request.getTitle(), request.getDate(), DoubleTap.since()).stream()
                .filter(s -> Objects.equals(s.getMemo(), request.getMemo())).findFirst();
        if (tapped.isPresent()) {
            return CalendarEventResponse.of(tapped.get(), DistinctNames.load(userRepository));
        }

        Schedule schedule = scheduleRepository.save(
                Schedule.builder()
                        .title(request.getTitle())
                        .date(request.getDate())
                        .memo(request.getMemo())
                        .createdBy(user)
                        .build()
        );

        return CalendarEventResponse.of(schedule, DistinctNames.load(userRepository));
    }

    // 일정 삭제 (임원만)
    @Transactional
    public void delete(Long scheduleId) {
        Schedule schedule = scheduleRepository.findByIdForUpdate(scheduleId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 일정입니다."
                ));

        scheduleRepository.delete(schedule);
    }

}
