package com.smash.api.assignment;

import com.smash.common.response.ApiResponse;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequiredArgsConstructor
public class AssignmentController {

    private final AssignmentService assignmentService;

    @PutMapping("/api/v1/me/availability")
    public ResponseEntity<ApiResponse<List<AvailabilityResponse>>> submitAvailability(
            @AuthenticationPrincipal Long userId, // JWT에서 userId 꺼내기
            @RequestBody @Valid AvailabilityRequest request // JSON을 AvailabilityRequest로 변환 + 검증
    ) {
        return ResponseEntity.ok(ApiResponse.success( // HTTP 200으로 응답
                assignmentService.submitAvailability(userId, request) // 비즈니스 로직 실행
        ));
    }

    @GetMapping("/api/v1/me/availability")
    public ResponseEntity<ApiResponse<List<AvailabilityResponse>>> getMyAvailability(
            @AuthenticationPrincipal Long userId
    ) {
        return ResponseEntity.ok(ApiResponse.success(
                assignmentService.getMyAvailability(userId)));
    }

    @PostMapping("/api/v1/admin/assignment/preview")
    public ResponseEntity<ApiResponse<AssignmentPreviewResponse>> preview() {
        return ResponseEntity.ok(ApiResponse.success(assignmentService.preview()));
    }

    @PostMapping("/api/v1/admin/assignment/confirm")
    public ResponseEntity<ApiResponse<Void>> confirm(
            @RequestBody @Valid AssignmentConfirmRequest request
    ) {
        assignmentService.confirm(request);
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    @PatchMapping("/api/v1/admin/members/{userId}/group")
    public ResponseEntity<ApiResponse<Void>> assignMember(
            @PathVariable Long userId,
            @RequestBody GroupAssignRequest request
    ) {
        assignmentService.assignMember(userId, request.getGroupId());
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    // 조 비우기 (미배정으로 되돌리기). 이미 조가 없으면 그대로 성공한다
    @DeleteMapping("/api/v1/admin/members/{userId}/group")
    public ResponseEntity<ApiResponse<Void>> releaseMember(@PathVariable Long userId) {
        assignmentService.releaseMember(userId);
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    @GetMapping("/api/v1/admin/members/unassigned")
    public ResponseEntity<ApiResponse<List<AssignmentPreviewResponse.UnassignedItem>>> getUnassigned() {
        return ResponseEntity.ok(ApiResponse.success(
                assignmentService.getUnassignedMembers()
        ));
    }

    // 새 학기 초기화 영향 요약 (읽기 전용): 실행하기 전에 무엇이 얼마나 바뀌는지 보여 주려는 것
    @GetMapping("/api/v1/admin/semester/reset/summary")
    public ResponseEntity<ApiResponse<SemesterResetSummaryResponse>> getResetSummary() {
        return ResponseEntity.ok(ApiResponse.success(assignmentService.getSemesterResetSummary()));
    }

    // 요청 본문이 없다 (옛 앱 호환). 응답의 releasedCount는 그대로이고 건수 필드가 더해졌다
    @PostMapping("/api/v1/admin/semester/reset")
    public ResponseEntity<ApiResponse<SemesterResetResponse>> resetSemester(
            @AuthenticationPrincipal Long adminId
    ) {
        return ResponseEntity.ok(ApiResponse.success(assignmentService.resetSemester(adminId)));
    }

    @GetMapping("/api/v1/admin/availability/status")
    public ResponseEntity<ApiResponse<AvailabilityStatusResponse>> getAvailabilityStatus() {
        return ResponseEntity.ok(ApiResponse.success(assignmentService.getAvailabilityStatus()));
    }

    @DeleteMapping("/api/v1/admin/availability")
    public ResponseEntity<ApiResponse<Void>> resetAll() {
        assignmentService.resetAllAvailability();
        return ResponseEntity.ok(ApiResponse.success(null));
    }
}
