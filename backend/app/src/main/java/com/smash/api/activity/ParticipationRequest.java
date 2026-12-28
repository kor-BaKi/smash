package com.smash.api.activity;

import java.time.LocalDate;
import com.smash.domain.participation.ParticipationType;
import jakarta.validation.constraints.NotNull;
import lombok.Getter;

@Getter
public class ParticipationRequest {

    @NotNull(message = "참여 유형을 선택해주세요.")
    private ParticipationType type;

    private Long targetActivityId; // 이월일때만 필요

    private LocalDate targetDate; // 이월일 때 활동 id 대신 보낼 수 있다 (예정 날짜는 활동 id가 없다). 둘 다 보내면 같은 날이어야 한다
}
