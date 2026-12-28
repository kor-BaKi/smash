package com.smash.api.duesround;

import com.smash.domain.duesround.DuesLevel;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import lombok.Builder;
import lombok.Getter;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

/** 회비 회차 API의 응답들 */
public final class DuesRoundResponses {

    private DuesRoundResponses() {
    }

    @Getter
    @Builder
    public static class GroupRef {
        private Long groupId;
        private TimeSlot timeSlot;
    }

    @Getter
    @Builder
    public static class FreePeriodRef {
        private Long id;
        private LocalDate startDate;
        private LocalDate endDate;
    }

    @Getter
    @Builder
    public static class RoundRef {
        private Long id;
        private String name;
        private LocalDate startDate;
        private LocalDate endDate;
    }

    @Getter
    @Builder
    public static class PreviewDay {
        private DayOfWeek dayOfWeek;
        private int sessionCount;
        private List<LocalDate> dates;
        private List<LocalDate> freeDates;           // 뺀 자유활동 날짜
        private List<LocalDate> outOfSemesterDates;  // 뺀 학기 밖 날짜
        private int amount;
        private List<GroupRef> groups;
    }

    /** 미리보기. 경고(직전 회차와 사이의 빠지는 평일, 겹치는 회차)는 오류가 아니라 정보다 */
    @Getter
    @Builder
    public static class Preview {
        private LocalDate startDate;
        private LocalDate endDate;
        private int baseFee;
        private int perSessionFee;
        private List<PreviewDay> days;
        private List<FreePeriodRef> freePeriods;
        private LocalDate previousRoundEndDate;
        private List<LocalDate> gapWeekdays;
        private List<RoundRef> overlappingRounds;
    }

    @Getter
    @Builder
    public static class AmountView {
        private DayOfWeek dayOfWeek;
        private int sessionCount;
        private int amount;
    }

    /** 회차 목록과 저장 응답 */
    @Getter
    @Builder
    public static class Summary {
        private Long id;
        private String name;
        private LocalDate startDate;
        private LocalDate endDate;
        private LocalDate dueDate;
        private LocalDate payStartDate;      // 납부 시작일
        private boolean collectionStarted;   // 납부가 시작됐는가 (오늘 >= 납부 시작일)
        private int baseFee;
        private int perSessionFee;
        private List<AmountView> amounts;
    }

    @Getter
    @Builder
    public static class GroupStatus {
        private Long groupId;
        private DayOfWeek dayOfWeek;
        private TimeSlot timeSlot;
        private int memberCount;
        private int expectedAmount;
        private int checkedCount;    // OPENED + CONFIRMED
        private int confirmedCount;  // CONFIRMED
    }

    @Getter
    @Builder
    public static class MemberStatus {
        private Long userId;
        private String name;
        private String distinctName; // 같은 이름이 있을 때만 (없으면 null)
        private String studentNo;
        private Long groupId;
        private DuesLevel level;
        private LocalDateTime revertedAt;
    }

    @Getter
    @Builder
    public static class Detail {
        private Long id;
        private String name;
        private LocalDate startDate;
        private LocalDate endDate;
        private LocalDate dueDate;
        private LocalDate payStartDate;      // 납부 시작일
        private boolean collectionStarted;   // 납부가 시작됐는가 (오늘 >= 납부 시작일)
        private int baseFee;
        private int perSessionFee;
        private List<AmountView> amounts;
        private List<GroupStatus> groups;
        private long totalExpectedAmount;
        private List<MemberStatus> members;
    }

    @Getter
    @Builder
    public static class PaymentState {
        private Long roundId;
        private Long userId;
        private DuesLevel level;
        private LocalDateTime revertedAt;
    }

    @Getter
    @Builder
    public static class ReminderResult {
        private int sentCount;
    }

    /** 조 계좌 (임원용). 계좌번호는 이 응답과 부원의 내 조 계좌로만 내려간다 */
    @Getter
    @Builder
    public static class AccountView {
        private Long groupId;
        private DayOfWeek dayOfWeek;
        private TimeSlot timeSlot;
        private boolean registered;
        private String bankName;
        private String accountNumber;
        private String accountHolder;
    }
}
