package com.smash.api.semester;

import com.smash.domain.semester.Semester;
import lombok.Builder;
import lombok.Getter;

import java.time.LocalDate;

@Getter
@Builder
public class SemesterResponse {

    private Long id;
    private LocalDate startDate;
    private LocalDate endDate;
    private SemesterStatus status;

    public static SemesterResponse of(Semester semester, LocalDate today) {
        return SemesterResponse.builder()
                .id(semester.getId())
                .startDate(semester.getStartDate())
                .endDate(semester.getEndDate())
                .status(statusOf(semester, today))
                .build();
    }

    static SemesterStatus statusOf(Semester semester, LocalDate today) {
        if (today.isBefore(semester.getStartDate())) return SemesterStatus.UPCOMING;
        if (today.isAfter(semester.getEndDate())) return SemesterStatus.ENDED;
        return SemesterStatus.ONGOING;
    }
}
