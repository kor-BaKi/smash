package com.smash.api.attendent;

import com.smash.api.guarantee.GuaranteePeriod;
import com.smash.api.guarantee.PeriodKind;
import lombok.Builder;
import lombok.Getter;

import java.time.LocalDate;

/** 임원 출석 현황 응답에 붙는 보장 기간 (date 파라미터를 줬을 때만) */
@Getter
@Builder
public class PeriodView {

    private LocalDate startDate;
    private LocalDate endDate;
    private PeriodKind kind;   // ROUND | CALENDAR
    private Long roundId;      // CALENDAR이면 null
    private String label;
    private boolean ended;     // 종료일이 서버 오늘보다 앞이면 true (종료일 당일은 아직 진행 중)

    public static PeriodView of(GuaranteePeriod p, LocalDate today) {
        return PeriodView.builder().startDate(p.startDate()).endDate(p.endDate()).kind(p.kind())
                .roundId(p.roundId()).label(p.label()).ended(p.endedBefore(today)).build();
    }
}
