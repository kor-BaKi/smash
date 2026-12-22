package com.smash.api.semester;

import com.smash.common.response.ApiResponse;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequiredArgsConstructor
public class SemesterController {

    private final SemesterService semesterService;
    private final SemesterFacade semesterFacade;

    // 임원: 학기 목록 (시작일 오름차순)
    @GetMapping("/api/v1/admin/semesters")
    public ResponseEntity<ApiResponse<List<SemesterResponse>>> getAll() {
        return ResponseEntity.ok(ApiResponse.success(semesterService.getAll()));
    }

    @PostMapping("/api/v1/admin/semesters")
    public ResponseEntity<ApiResponse<SemesterResponse>> add(
            @RequestBody @Valid SemesterRequest request) {
        return ResponseEntity.ok(ApiResponse.success(semesterFacade.add(request)));
    }

    @PutMapping("/api/v1/admin/semesters/{id}")
    public ResponseEntity<ApiResponse<SemesterResponse>> update(
            @PathVariable Long id,
            @RequestBody @Valid SemesterRequest request) {
        return ResponseEntity.ok(ApiResponse.success(semesterFacade.update(id, request)));
    }

    @DeleteMapping("/api/v1/admin/semesters/{id}")
    public ResponseEntity<ApiResponse<Void>> delete(@PathVariable Long id) {
        semesterFacade.delete(id);
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    // 부원용 (로그인한 모든 사용자): 지금이 학기 중인지, 다음 학기는 언제인지. admin 경로 밖
    @GetMapping("/api/v1/semesters/current")
    public ResponseEntity<ApiResponse<SemesterCurrentResponse>> getCurrent() {
        return ResponseEntity.ok(ApiResponse.success(semesterService.getCurrent()));
    }
}
