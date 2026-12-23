package com.smash.api.duesround;

import com.smash.domain.group.DayOfWeek;
import jakarta.validation.constraints.NotNull;
import lombok.Getter;
import lombok.Setter;

import java.time.LocalDate;
import java.util.List;

/** 회차 저장(POST, PUT) 요청. baseFee와 perSessionFee를 안 보내면 기본값(5,000원, 2,000원)을 쓴다 */
@Getter
@Setter
public class DuesRoundRequest {

    private String name;

    @NotNull(message = "시작일을 입력해주세요.")
    private LocalDate startDate;

    @NotNull(message = "종료일을 입력해주세요.")
    private LocalDate endDate;

    @NotNull(message = "납부 기한을 입력해주세요.")
    private LocalDate dueDate;

    private Integer baseFee;
    private Integer perSessionFee;

    /** 요일별 금액 덮어쓰기 (금액만. 횟수는 서버가 계산한다) */
    private List<AmountItem> amounts;

    @Getter
    @Setter
    public static class AmountItem {
        private DayOfWeek dayOfWeek;
        private Integer amount;
    }
}
