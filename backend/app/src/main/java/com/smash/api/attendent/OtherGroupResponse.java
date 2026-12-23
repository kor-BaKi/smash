package com.smash.api.attendent;

import lombok.Builder;
import lombok.Getter;

import java.time.LocalDate;
import java.util.List;

@Getter
@Builder
@com.fasterxml.jackson.annotation.JsonInclude(com.fasterxml.jackson.annotation.JsonInclude.Include.NON_NULL)
public class OtherGroupResponse {

    private Long userId;
    private String name;
    private int count;
    private List<ActivityInfo> activities;
    private PeriodView period; // date 경로에서만

    @Getter
    @Builder
    public static class ActivityInfo {
        private Long activityId;
        private LocalDate date;
        private String groupLabel;
    }
}
