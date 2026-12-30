package com.smash.api.transport;

import com.smash.common.response.ApiResponse;
import lombok.RequiredArgsConstructor;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

@RestController
@RequiredArgsConstructor
public class TaxiSettlementController {

    private final TaxiSettlementService taxiSettlementService;

    // 정산 생성
    @PostMapping("/api/v1/activities/{activityId}/transport-groups/{groupId}/settlement")
    public ResponseEntity<ApiResponse<TaxiSettlementResponse>> create(
            @PathVariable Long activityId,
            @PathVariable Long groupId,
            @RequestBody @Valid TaxiSettlementRequest request,
            @AuthenticationPrincipal Long userId

    ) {
        return ResponseEntity.ok(ApiResponse.success(taxiSettlementService.create(activityId, groupId, request, userId)));
    }

    // 정산 조회
    @GetMapping("/api/v1/activities/{activityId}/transport-groups/{groupId}/settlement")
    public ResponseEntity<ApiResponse<TaxiSettlementResponse>> getSettlement(
            @PathVariable Long activityId,
            @PathVariable Long groupId,
            @AuthenticationPrincipal Long requesterId
    ) {
        return ResponseEntity.ok(ApiResponse.success(taxiSettlementService.getSettlement(activityId, groupId, requesterId)));
    }

    // 송금 확인. 본문의 값으로 바꾼다. 본문이 없으면 옛 앱이 보낸 것으로 보고 지금 값을 뒤집는다 (앱이 모두 바뀌면 지운다)
    @PatchMapping("/api/v1/settlements/{settlementId}/payments/{userId}")
    public ResponseEntity<ApiResponse<Void>> changePayment(
            @PathVariable Long settlementId,
            @PathVariable Long userId,
            @RequestBody(required = false) @Valid TaxiPaymentRequest request,
            @AuthenticationPrincipal Long requesterId
    ) {
        taxiSettlementService.changePayment(settlementId, userId, requesterId,
                request == null ? null : request.getPaid());
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    // 정산 삭제
    @DeleteMapping("/api/v1/settlements/{settlementId}")
    public ResponseEntity<ApiResponse<Void>> delete(
            @PathVariable Long settlementId,
            @AuthenticationPrincipal Long requesterId
    ) {
        taxiSettlementService.delete(settlementId, requesterId);
        return ResponseEntity.ok(ApiResponse.success(null));
    }
}
