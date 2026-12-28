package com.smash.api.attendent;

import lombok.Builder;
import lombok.Getter;

@Getter
@Builder
@com.fasterxml.jackson.annotation.JsonInclude(com.fasterxml.jackson.annotation.JsonInclude.Include.NON_NULL)
public class ShortfallResponse {

    private Long userId;
    private String name;
    @com.fasterxml.jackson.annotation.JsonInclude // 값이 없어도 null로 내려준다
    private String distinctName; // 같은 이름이 있을 때만 (없으면 null)
    private String groupLabel;
    private int fulfilled;
    private int guaranteed;
    private int shortfall;
    // date 경로에서만 (year/month 경로에서는 응답에 없다)
    private PeriodView period;
    private Integer remaining;
    private Boolean isFinalShortfall;

}
