package com.smash.api.duesround;

import com.smash.common.response.ApiResponse;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.time.Clock;
import java.time.LocalDate;
import java.util.List;

import com.smash.api.duesround.DuesRoundResponses.*;

/** 회비 회차 관리 API (ADMIN 전용: SecurityConfig의 /api/v1/admin/**) */
@RestController
@RequiredArgsConstructor
public class DuesRoundController {

    private final DuesRoundService roundService;
    private final DuesRoundFacade roundFacade;
    private final DuesPushService pushService;
    private final GroupAccountService accountService;
    private final Clock clock;

    // 미리보기 (저장하지 않는다). 날짜와 금액은 문자열로 받아 서비스에서 검사한다: 형식이 틀리면 INVALID_INPUT 400
    @GetMapping("/api/v1/admin/dues/rounds/preview")
    public ResponseEntity<ApiResponse<Preview>> preview(
            @RequestParam(required = false) String startDate,
            @RequestParam(required = false) String endDate,
            @RequestParam(required = false) String baseFee,
            @RequestParam(required = false) String perSessionFee) {
        return ResponseEntity.ok(ApiResponse.success(
                roundService.preview(startDate, endDate, baseFee, perSessionFee)));
    }

    @PostMapping("/api/v1/admin/dues/rounds")
    public ResponseEntity<ApiResponse<Summary>> create(@RequestBody @Valid DuesRoundRequest request) {
        return ResponseEntity.ok(ApiResponse.success(roundFacade.create(request)));
    }

    @GetMapping("/api/v1/admin/dues/rounds")
    public ResponseEntity<ApiResponse<List<Summary>>> list() {
        return ResponseEntity.ok(ApiResponse.success(roundService.list()));
    }

    @GetMapping("/api/v1/admin/dues/rounds/{id}")
    public ResponseEntity<ApiResponse<Detail>> detail(@PathVariable Long id) {
        return ResponseEntity.ok(ApiResponse.success(roundService.detail(id)));
    }

    @PutMapping("/api/v1/admin/dues/rounds/{id}")
    public ResponseEntity<ApiResponse<Summary>> update(
            @PathVariable Long id, @RequestBody @Valid DuesRoundRequest request) {
        return ResponseEntity.ok(ApiResponse.success(roundFacade.update(id, request)));
    }

    @DeleteMapping("/api/v1/admin/dues/rounds/{id}")
    public ResponseEntity<ApiResponse<Void>> delete(@PathVariable Long id) {
        roundService.delete(id);
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    @PutMapping("/api/v1/admin/dues/rounds/{id}/members/{userId}/payment")
    public ResponseEntity<ApiResponse<PaymentState>> setPayment(
            @AuthenticationPrincipal Long adminId,
            @PathVariable Long id, @PathVariable Long userId,
            @RequestBody @Valid PaymentCheckRequest request) {
        return ResponseEntity.ok(ApiResponse.success(
                roundService.setPayment(id, userId, request.getChecked(), adminId)));
    }

    // 미납자에게만 푸시. 같은 회차, 같은 범위, 같은 날에는 한 번만 (두 번째는 409 REMINDER_ALREADY_SENT).
    // 발송은 응답 뒤에 하므로 sentCount는 보낸 인원이 아니라 알림 대상 인원이다
    @PostMapping("/api/v1/admin/dues/rounds/{id}/reminders")
    public ResponseEntity<ApiResponse<ReminderResult>> remind(
            @PathVariable Long id, @RequestBody(required = false) ReminderRequest request) {
        Long groupId = request == null ? null : request.getGroupId();
        int sent = pushService.sendManualReminder(id, groupId, LocalDate.now(clock));
        return ResponseEntity.ok(ApiResponse.success(ReminderResult.builder().sentCount(sent).build()));
    }

    @GetMapping("/api/v1/admin/dues/accounts")
    public ResponseEntity<ApiResponse<List<AccountView>>> accounts() {
        return ResponseEntity.ok(ApiResponse.success(accountService.list()));
    }

    @PutMapping("/api/v1/admin/dues/accounts/{groupId}")
    public ResponseEntity<ApiResponse<AccountView>> putAccount(
            @AuthenticationPrincipal Long adminId,
            @PathVariable Long groupId, @RequestBody GroupAccountRequest request) {
        return ResponseEntity.ok(ApiResponse.success(accountService.put(groupId, request, adminId)));
    }
}
