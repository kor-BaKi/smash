package com.smash.api.admin;

import lombok.Getter;

@Getter
public class DistinctNameRequest {
    private String distinctName; // 1~10자. 앞뒤 공백은 서버가 지운다
}
