package com.smash.api.semester;

import com.smash.domain.semester.Semester;
import lombok.Builder;
import lombok.Getter;

import java.time.LocalDate;

/** 부원용 학기 상태: 지금이 학기 중인지, 다음 학기는 언제인지 */
@Getter
@Builder
public class SemesterCurrentResponse {

    private boolean registered; // 등록된 학기가 하나라도 있는가
    private boolean inSemester; // 오늘이 학기 안인가 (등록된 학기가 없으면 true)
    private Range current;      // 오늘을 포함하는 학기 (없으면 null)
    private Range next;         // 오늘 이후 가장 먼저 시작하는 학기 (없으면 null)
    private LocalDate today;    // 서버 날짜 (Asia/Seoul)

    @Getter
    @Builder
    public static class Range {
        private LocalDate startDate;
        private LocalDate endDate;

        public static Range of(Semester semester) {
            return Range.builder()
                    .startDate(semester.getStartDate())
                    .endDate(semester.getEndDate())
                    .build();
        }
    }
}
