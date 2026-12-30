package com.smash.api.transport;

import jakarta.validation.constraints.NotNull;
import lombok.Getter;
import lombok.NoArgsConstructor;

/** 송금 확인 요청: 바꾸려는 값 */
@Getter
@NoArgsConstructor
public class TaxiPaymentRequest {

    @NotNull(message = "송금 확인 여부를 보내 주세요.")
    private Boolean paid;
}
