package com.smash.api.activity;

import com.smash.common.response.ApiResponse;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequiredArgsConstructor
public class MyParticipationController {

    private final MyParticipationService myParticipationService;

    // 내 참여 기록 (달력 탭용): 기간 안 활동에 대한 내 응답과 달별 요약. 본인 기록만 (JWT 기준)
    // from/to는 문자열로 받아 서비스에서 검사한다: 형식이 틀리면 INVALID_INPUT 400 (스프링 기본 변환 오류는 500이 된다)
    @GetMapping("/api/v1/me/participations")
    public ResponseEntity<ApiResponse<MyParticipationResponse>> getMyParticipations(
            @AuthenticationPrincipal Long userId,
            @RequestParam(required = false) String from,
            @RequestParam(required = false) String to
    ) {
        return ResponseEntity.ok(ApiResponse.success(
                myParticipationService.getMyParticipations(userId, from, to)));
    }
}
