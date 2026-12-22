package com.smash.api.schedule;

import com.fasterxml.jackson.annotation.JsonProperty;
import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import lombok.Builder;

@Builder
public class ScheduleResponse {

    private Long id;
    private DayOfWeek dayOfWeek;
    private TimeSlot timeSlot;
    private boolean isActive;
    private boolean groupExists; // 그 요일과 시간대의 조가 만들어져 있는가 (없으면 켜도 활동이 생기지 않는다)

    public Long getId() { return id; }
    public DayOfWeek getDayOfWeek() { return dayOfWeek; }
    public TimeSlot getTimeSlot() { return timeSlot; }

    @JsonProperty("groupExists")
    public boolean isGroupExists() { return groupExists; }

    @JsonProperty("isActive")
    public boolean isActive() { return isActive; }

    public static ScheduleResponse of(ActivitySchedule schedule, boolean groupExists) {
        return ScheduleResponse.builder()
                .id(schedule.getId())
                .dayOfWeek(schedule.getDayOfWeek())
                .timeSlot(schedule.getTimeSlot())
                .isActive(schedule.isActive())
                .groupExists(groupExists)
                .build();
    }
}
