package com.smash.api.duesround;

import jakarta.validation.constraints.NotNull;
import lombok.Getter;
import lombok.Setter;

@Getter
@Setter
public class PaymentCheckRequest {

    @NotNull(message = "checked를 입력해주세요.")
    private Boolean checked;
}
