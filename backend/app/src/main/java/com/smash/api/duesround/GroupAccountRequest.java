package com.smash.api.duesround;

import lombok.Getter;
import lombok.Setter;

/** toString을 만들지 않는다 (계좌번호가 로그에 남지 않게) */
@Getter
@Setter
public class GroupAccountRequest {
    private String bankName;
    private String accountNumber;
    private String accountHolder;
}
