package com.smash.api.activity;

import com.fasterxml.jackson.annotation.JsonProperty;
import lombok.Builder;
import lombok.Getter;

import java.time.LocalDate;
import java.util.List;

/**
 * 내 참여 기록 (달력 탭용). 요청한 기간(from~to) 안의 활동에 대한 내 응답 목록과, 기간이 걸친 달마다의 요약을 담는다.
 * 날짜는 모두 서버가 정한 활동 날짜 그대로이다 (앱이 자기 시계로 판단하지 않는다).
 */
@Getter
@Builder
public class MyParticipationResponse {

    private LocalDate from;
    private LocalDate to;
    private List<Item> items;   // 활동 날짜 오름차순, 같은 날이면 활동 id 순
    private List<MonthSummary> months; // 기간이 걸친 달마다 하나씩 (오래된 달부터). 예전 방식(달력 월) 그대로
    private LocalDate today;            // 서버 오늘 (Asia/Seoul). 앱이 자기 시계로 판단하지 않게
    private List<PeriodSummary> periods; // 요청 범위와 겹치는 모든 보장 기간 (시작일 순서). 고정 분모 기준

    /** 활동 하나에 대한 내 응답 하나 */
    @Getter
    @Builder
    public static class Item {
        private Long activityId;
        private LocalDate activityDate;
        private Long groupId;
        private String groupLabel;     // 예: "수 1-3시"
        private String timeSlot;       // SLOT_13_15 | SLOT_15_17
        private String timeSlotLabel;  // 예: "1-3시"
        private String type;           // REGULAR | CARRYOVER | OTHER_GROUP | FREE_ATTEND | ABSENT
        private Long carryoverTargetActivityId; // 이월일 때만. 예정 날짜를 썼으면 null
        private LocalDate carryoverTargetDate;  // 이월일 때만, 아니면 null
        private boolean free;          // 자유활동 여부 (활동의 종류가 FREE)

        @JsonProperty("isFree")
        public boolean isFree() { return free; }
    }

    /** 한 달 요약. 기간이 달의 일부만 걸쳐도 그 달 전체를 센다 */
    @Getter
    @Builder
    public static class MonthSummary {
        private int year;
        private int month;
        private int guaranteedCount;   // 내 조의 그 달 정규 활동 수 (취소 제외, 보통 4). 조가 없으면 0
        private int participatedCount; // 그 달 정규 참여 + 이월 (취소된 활동 제외, 자유활동 참여와 타조참 제외)
    }

    /** 보장 기간 하나의 요약. 기간 전체를 센다 (요청 범위에 일부만 걸쳐도) */
    @Getter
    @Builder
    public static class PeriodSummary {
        private LocalDate startDate;
        private LocalDate endDate;
        private String kind;            // ROUND | CALENDAR
        private Long roundId;           // CALENDAR이면 null
        private String label;           // 회차 이름 또는 "11월"
        private int guaranteedCount;    // 고정 분모 (조가 없으면 0)
        private int participatedCount;  // 기간 안 REGULAR + CARRYOVER (취소된 활동 제외)
    }
}
