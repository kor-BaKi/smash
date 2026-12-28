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
    @com.fasterxml.jackson.annotation.JsonInclude // 값이 없어도 null로 내려준다
    private String distinctName; // 같은 이름이 있을 때만 (없으면 null)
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
