package com.smash.api.attendent;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;
import lombok.Builder;
import lombok.Getter;

import java.util.List;

@Getter
@Builder
@JsonInclude(JsonInclude.Include.NON_NULL)
public class AttendanceResponse { // 조별 충족 현황. 조 정보 및 부원별 충족 결과

    private Long groupId;
    private String groupLabel;
    private int year;
    private int month;
    private int guaranteedCount;
    private List<MemberAttendance> members;
    private PeriodView period; // date 파라미터로 조회했을 때만 (year/month 경로에서는 응답에 없다)

    @Builder
    public static class MemberAttendance {
        private Long userId;
        private String name;
        private String distinctName; // 같은 이름이 있을 때만 (없으면 null)
        private int fulfilled;  // 참여 횟수
        private int guaranteed; // 보장된 활동 횟수 (보통 4)
        private int shortfall; // 미달 횟수 (불참 횟수)
        private boolean isShortfall;
        private Integer remaining;          // date 경로에서만: max(0, 보장 - 충족)
        private Boolean isFinalShortfall;   // date 경로에서만: 기간이 끝났고 remaining > 0

        @JsonProperty("userId")
        public Long getUserId() { return userId; }

        @JsonProperty("name")
        public String getName() { return name; }

        @JsonProperty("distinctName")
        public String getDistinctName() { return distinctName; }

        @JsonProperty("fulfilled")
        public int getFulfilled() { return fulfilled; }

        @JsonProperty("guaranteed")
        public int getGuaranteed() { return guaranteed; }

        @JsonProperty("shortfall")
        public int getShortfall() { return shortfall; }

        @JsonProperty("isShortfall")
        public boolean getIsShortfall() { return isShortfall; }

        @JsonProperty("remaining")
        @JsonInclude(JsonInclude.Include.NON_NULL)
        public Integer getRemaining() { return remaining; }

        @JsonProperty("isFinalShortfall")
        @JsonInclude(JsonInclude.Include.NON_NULL)
        public Boolean getIsFinalShortfall() { return isFinalShortfall; }
    }
}
