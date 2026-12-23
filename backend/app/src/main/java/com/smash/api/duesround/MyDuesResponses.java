package com.smash.api.duesround;

import com.smash.domain.duesround.DuesLevel;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import lombok.Builder;
import lombok.Getter;

import java.time.LocalDate;

/** 부원용 회비 응답들 */
public final class MyDuesResponses {

    private MyDuesResponses() {
    }

    @Getter
    @Builder
    public static class MyGroup {
        private Long groupId;
        private DayOfWeek dayOfWeek;
        private TimeSlot timeSlot;
    }

    /** 내 조 계좌. toString을 만들지 않는다 */
    @Getter
    @Builder
    public static class Account {
        private String bankName;
        private String accountNumber;
        private String accountHolder;
    }

    @Getter
    @Builder
    public static class Current {
        private Long roundId;
        private String name;
        private LocalDate startDate;
        private LocalDate endDate;
        private LocalDate dueDate;
        private LocalDate payStartDate;  // 납부 시작일
        private LocalDate today;
        private boolean overdue;   // 기한 < 오늘
        private int sessionCount;
        private int baseFee;
        private int perSessionFee;
        private int amount;
        private DuesLevel level;
        private boolean reverted;  // 임원이 되돌렸고 아직 CONFIRMED가 아님
        private MyGroup myGroup;
        private Account account;   // 내 조 계좌 (미등록이면 null)
    }

    @Getter
    @Builder
    public static class HistoryItem {
        private Long roundId;
        private String name;
        private LocalDate startDate;
        private LocalDate endDate;
        private LocalDate dueDate;
        private int amount;
        private int sessionCount;
        private DuesLevel level;
    }

    @Getter
    @Builder
    public static class LevelResult {
        private Long roundId;
        private DuesLevel level;
    }
}
