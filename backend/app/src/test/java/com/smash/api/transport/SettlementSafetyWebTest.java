package com.smash.api.transport;

import com.smash.common.exception.BusinessException;
import com.smash.common.exception.GlobalExceptionHandler;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.List;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** HTTP 응답 형식: 상태 코드, 에러 코드와 문구, @Valid 동작 (서비스는 목) */
class SettlementSafetyWebTest {

    private final TaxiSettlementService settlementService = mock(TaxiSettlementService.class);
    private final TransportService transportService = mock(TransportService.class);
    private MockMvc mvc;

    @BeforeEach
    void setUp() {
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(1L, null, List.of()));
        mvc = MockMvcBuilders
                .standaloneSetup(new TaxiSettlementController(settlementService), new TransportController(transportService))
                .setControllerAdvice(new GlobalExceptionHandler())
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver())
                .build();
    }

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    private static final String PATH = "/api/v1/activities/5/transport-groups/3/settlement";

    @Test
    @DisplayName("정산 등록: 총액이 없으면 400 INVALID_INPUT (이전에는 검사 없이 서비스까지 갔다)")
    void create_missingAmount_is400() throws Exception {
        mvc.perform(post(PATH).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"accountBank\":\"국민은행\",\"accountNumber\":\"123-456-789\"}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.success").value(false))
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"))
                .andExpect(jsonPath("$.error.message").value("총 금액을 입력해주세요."));
        verifyNoInteractions(settlementService);
    }

    @Test
    @DisplayName("정산 등록: 앱이 보내는 정상 요청은 그대로 서비스에 전달되고 200")
    void create_appRequest_passesThrough() throws Exception {
        mvc.perform(post(PATH).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"totalAmount\":12000,\"accountBank\":\"국민은행\","
                                + "\"accountNumber\":\"123456-01-234567\",\"sendNotification\":true}"))
                .andExpect(status().isOk());
        verify(settlementService).create(eq5(), eq3(), any(TaxiSettlementRequest.class), eq1());
    }

    @Test
    @DisplayName("정산 등록: 서버 검증 위반은 400 INVALID_INPUT과 해요체 문구")
    void create_policyViolation_is400() throws Exception {
        when(settlementService.create(anyLong(), anyLong(), any(), anyLong()))
                .thenThrow(new BusinessException("INVALID_INPUT", SettlementPolicy.AMOUNT_MESSAGE));
        mvc.perform(post(PATH).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"totalAmount\":0,\"accountBank\":\"국민은행\",\"accountNumber\":\"123-456-789\"}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"))
                .andExpect(jsonPath("$.error.message").value(SettlementPolicy.AMOUNT_MESSAGE));
    }

    @Test
    @DisplayName("정산 조회: 정산이 없으면 상태는 기존과 같은 404, 코드는 SETTLEMENT_NOT_FOUND, 문구는 기존 그대로")
    void get_none_is404_withOwnCode() throws Exception {
        when(settlementService.getSettlement(anyLong(), anyLong(), anyLong()))
                .thenThrow(new BusinessException("SETTLEMENT_NOT_FOUND", "정산 정보가 없습니다."));
        mvc.perform(get(PATH))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.success").value(false))
                .andExpect(jsonPath("$.error.code").value("SETTLEMENT_NOT_FOUND"))
                .andExpect(jsonPath("$.error.message").value("정산 정보가 없습니다."));
    }

    @Test
    @DisplayName("호차 재배정과 초기화: 정산이 있으면 409 SETTLEMENT_EXISTS와 해요체 안내")
    void reassignAndReset_blocked_is409() throws Exception {
        BusinessException blocked = new BusinessException("SETTLEMENT_EXISTS",
                "정산이 등록된 호차가 있어서 바꿀 수 없어요. 결제자가 정산을 삭제한 뒤에 바꿀 수 있어요.");
        when(transportService.assign(anyLong(), any())).thenThrow(blocked);
        doThrow(blocked).when(transportService).reset(anyLong());

        mvc.perform(post("/api/v1/admin/activities/5/transport-groups")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"groups\":[{\"memberIds\":[1,2]}]}"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("SETTLEMENT_EXISTS"))
                .andExpect(jsonPath("$.error.message").value(blocked.getMessage()));
        mvc.perform(delete("/api/v1/admin/activities/5/transport-groups"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("SETTLEMENT_EXISTS"));
    }

    private static long eq5() { return org.mockito.ArgumentMatchers.eq(5L); }
    private static long eq3() { return org.mockito.ArgumentMatchers.eq(3L); }
    private static long eq1() { return org.mockito.ArgumentMatchers.eq(1L); }
}
