package com.smash.api.attendent;

import lombok.Builder;
import lombok.Getter;

@Getter
@Builder
@com.fasterxml.jackson.annotation.JsonInclude(com.fasterxml.jackson.annotation.JsonInclude.Include.NON_NULL)
public class ShortfallResponse {

    private Long userId;
    private String name;
    private String groupLabel;
    private int fulfilled;
    private int guaranteed;
    private int shortfall;
    // date 경로에서만 (year/month 경로에서는 응답에 없다)
    private PeriodView period;
    private Integer remaining;
    private Boolean isFinalShortfall;

}
