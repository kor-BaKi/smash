package com.smash.common.exception;

import com.smash.common.response.ApiResponse;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;

import static org.assertj.core.api.Assertions.assertThat;

class GlobalExceptionHandlerTest {

    private final GlobalExceptionHandler handler = new GlobalExceptionHandler();

    @Test
    @DisplayName("LAST_ADMIN: HTTP 400 으로 내려가고 코드와 메시지가 응답 본문에 담긴다")
    void lastAdmin_isBadRequest_withCodeAndMessage() {
        BusinessException e = new BusinessException(
                "LAST_ADMIN", "마지막 임원은 탈퇴할 수 없습니다. 다른 임원을 먼저 지정해 주세요.");

        ResponseEntity<ApiResponse<Void>> response = handler.handleBusinessException(e);

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(response.getBody()).isNotNull();
        assertThat(response.getBody().isSuccess()).isFalse();
        assertThat(response.getBody().getError().getCode()).isEqualTo("LAST_ADMIN");
        assertThat(response.getBody().getError().getMessage())
                .isEqualTo("마지막 임원은 탈퇴할 수 없습니다. 다른 임원을 먼저 지정해 주세요.");
    }

    @Test
    @DisplayName("투표·모집 기간 검증 코드(INVALID_CLOSE_TIME, INVALID_PERIOD)도 HTTP 400")
    void validationCodes_areBadRequest() {
        assertThat(handler.handleBusinessException(
                new BusinessException("INVALID_CLOSE_TIME", "마감 시각은 지금보다 이후로 설정해 주세요."))
                .getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(handler.handleBusinessException(
                new BusinessException("INVALID_PERIOD", "모집 종료 시각은 시작 시각보다 이후로 설정해 주세요."))
                .getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
    }

    @Test
    @DisplayName("정산 코드: SETTLEMENT_EXISTS는 409, SETTLEMENT_NOT_FOUND는 기존과 같은 404이고 코드와 메시지가 본문에 담긴다")
    void settlementCodes() {
        ResponseEntity<ApiResponse<Void>> exists = handler.handleBusinessException(
                new BusinessException("SETTLEMENT_EXISTS", "정산이 등록된 호차가 있어서 바꿀 수 없어요."));
        assertThat(exists.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(exists.getBody().getError().getCode()).isEqualTo("SETTLEMENT_EXISTS");

        ResponseEntity<ApiResponse<Void>> notFound = handler.handleBusinessException(
                new BusinessException("SETTLEMENT_NOT_FOUND", "정산 정보가 없습니다."));
        assertThat(notFound.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(notFound.getBody().getError().getCode()).isEqualTo("SETTLEMENT_NOT_FOUND");
        assertThat(notFound.getBody().getError().getMessage()).isEqualTo("정산 정보가 없습니다.");
    }

    @Test
    @DisplayName("기존 정산 코드(RESOURCE_NOT_FOUND 404, ALREADY_EXISTS 409, FORBIDDEN 403, INVALID_INPUT 400)는 그대로")
    void existingCodes_unchanged() {
        assertThat(handler.handleBusinessException(new BusinessException("RESOURCE_NOT_FOUND", "x")).getStatusCode())
                .isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(handler.handleBusinessException(new BusinessException("ALREADY_EXISTS", "x")).getStatusCode())
                .isEqualTo(HttpStatus.CONFLICT);
        assertThat(handler.handleBusinessException(new BusinessException("FORBIDDEN", "x")).getStatusCode())
                .isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(handler.handleBusinessException(new BusinessException("INVALID_INPUT", "x")).getStatusCode())
                .isEqualTo(HttpStatus.BAD_REQUEST);
    }
}
