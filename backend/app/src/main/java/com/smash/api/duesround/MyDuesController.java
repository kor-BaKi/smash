package com.smash.api.duesround;

import com.smash.common.response.ApiResponse;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

import com.smash.api.duesround.MyDuesResponses.*;

/** 내 회비 (로그인한 모든 사용자, admin 경로 밖) */
@RestController
@RequiredArgsConstructor
public class MyDuesController {

    private final MyDuesService myDuesService;

    @GetMapping("/api/v1/me/dues/current")
    public ResponseEntity<ApiResponse<List<Current>>> current(@AuthenticationPrincipal Long userId) {
        return ResponseEntity.ok(ApiResponse.success(myDuesService.current(userId)));
    }

    @PostMapping("/api/v1/me/dues/rounds/{id}/opened")
    public ResponseEntity<ApiResponse<LevelResult>> opened(
            @AuthenticationPrincipal Long userId, @PathVariable Long id) {
        return ResponseEntity.ok(ApiResponse.success(myDuesService.opened(userId, id)));
    }

    @PostMapping("/api/v1/me/dues/rounds/{id}/confirm")
    public ResponseEntity<ApiResponse<LevelResult>> confirm(
            @AuthenticationPrincipal Long userId, @PathVariable Long id) {
        return ResponseEntity.ok(ApiResponse.success(myDuesService.confirm(userId, id)));
    }

    @GetMapping("/api/v1/me/dues/history")
    public ResponseEntity<ApiResponse<List<HistoryItem>>> history(@AuthenticationPrincipal Long userId) {
        return ResponseEntity.ok(ApiResponse.success(myDuesService.history(userId)));
    }
}
