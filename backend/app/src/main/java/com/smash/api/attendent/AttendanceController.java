package com.smash.api.attendent;

import com.smash.common.response.ApiResponse;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequiredArgsConstructor
public class AttendanceController {

    private final AttendanceService attendanceService;

    // E-1. 조별 충족 현황
    @GetMapping("/api/v1/admin/attendance")
    public ResponseEntity<ApiResponse<AttendanceResponse>> getAttendance(
            @RequestParam Long groupId,
            @RequestParam(required = false) Integer year,
            @RequestParam(required = false) Integer month,
            @RequestParam(required = false) String date
    ) throws MissingServletRequestParameterException {
        // date가 있으면 그 날짜의 보장 기간(고정 분모)으로. 없으면 지금까지처럼 year/month의 달력 월로
        if (date != null) {
            return ResponseEntity.ok(ApiResponse.success(attendanceService.getAttendanceByDate(groupId, date)));
        }
        requireYearMonth(year, month);
        return ResponseEntity.ok(ApiResponse.success(
                attendanceService.getAttendance(groupId, year, month)
        ));
    }

    // E-2. 미달 부원 필터
    @GetMapping("/api/v1/admin/attendance/shortfall")
    public ResponseEntity<ApiResponse<List<ShortfallResponse>>> getShortfall(
            @RequestParam(required = false) Integer year,
            @RequestParam(required = false) Integer month,
            @RequestParam(required = false) String date
    ) throws MissingServletRequestParameterException {
        if (date != null) {
            return ResponseEntity.ok(ApiResponse.success(attendanceService.getShortfallByDate(date)));
        }
        requireYearMonth(year, month);
        return ResponseEntity.ok(ApiResponse.success(
                attendanceService.getShortfall(year, month)
        ));
    }

    // E-3. 타조참 인원
    @GetMapping("/api/v1/admin/attendance/other-group")
    public ResponseEntity<ApiResponse<List<OtherGroupResponse>>> getOtherGroup(
            @RequestParam(required = false) Integer year,
            @RequestParam(required = false) Integer month,
            @RequestParam(required = false) String date
    ) throws MissingServletRequestParameterException {
        if (date != null) {
            return ResponseEntity.ok(ApiResponse.success(attendanceService.getOtherGroupByDate(date)));
        }
        requireYearMonth(year, month);
        return ResponseEntity.ok(ApiResponse.success(
                attendanceService.getOtherGroup(year, month)
        ));
    }

    // date가 없으면 year와 month가 필요하다. 빠졌을 때는 예전과 같은 예외(처리되지 않은 예외 → 500)를 그대로 낸다
    private static void requireYearMonth(Integer year, Integer month) throws MissingServletRequestParameterException {
        if (year == null) {
            throw new MissingServletRequestParameterException("year", "int");
        }
        if (month == null) {
            throw new MissingServletRequestParameterException("month", "int");
        }
    }
}
