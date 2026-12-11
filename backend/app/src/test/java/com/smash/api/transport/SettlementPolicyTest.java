package com.smash.api.transport;

import com.smash.common.exception.BusinessException;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.catchThrowable;

/** 정산 등록 입력 규칙의 경계값. 앱(총액 1~1,000,000, 계좌 8~20자리, 은행 필수)의 정상 값은 모두 통과해야 한다 */
class SettlementPolicyTest {

    private static SettlementPolicy.Validated ok(Integer amount, String bank, String account) {
        return SettlementPolicy.validate(amount, bank, account);
    }

    private static void rejects(Integer amount, String bank, String account, String message) {
        Throwable thrown = catchThrowable(() -> SettlementPolicy.validate(amount, bank, account));
        assertThat(thrown).isInstanceOf(BusinessException.class);
        BusinessException e = (BusinessException) thrown;
        assertThat(e.getCode()).isEqualTo("INVALID_INPUT");
        assertThat(e.getMessage()).isEqualTo(message);
    }

    @Test
    @DisplayName("총액: 1원과 서버 상한(10,000,000원)은 통과, 0과 음수와 상한 초과는 거절")
    void amount_bounds() {
        assertThat(ok(1, "국민은행", "12345678").totalAmount()).isEqualTo(1);
        assertThat(ok(10_000_000, "국민은행", "12345678").totalAmount()).isEqualTo(10_000_000);
        for (int bad : new int[] {0, -1, -32000, 10_000_001, Integer.MAX_VALUE, Integer.MIN_VALUE}) {
            rejects(bad, "국민은행", "12345678", SettlementPolicy.AMOUNT_MESSAGE);
        }
        rejects(null, "국민은행", "12345678", SettlementPolicy.AMOUNT_MESSAGE);
    }

    @Test
    @DisplayName("앱의 상한(1,000,000원)과 흔한 금액은 모두 통과한다")
    void appValues_pass() {
        for (int amount : new int[] {1, 3000, 12000, 32000, 999_999, 1_000_000}) {
            assertThatCode(() -> ok(amount, "카카오뱅크", "3333-01-1234567")).doesNotThrowAnyException();
        }
    }

    @Test
    @DisplayName("은행명: 빈 값, 공백만 있는 값, 30자 초과는 거절. 30자와 앞뒤 공백은 통과하고 공백은 지운다")
    void bank_rules() {
        rejects(1000, "", "12345678", SettlementPolicy.BANK_MESSAGE);
        rejects(1000, "   ", "12345678", SettlementPolicy.BANK_MESSAGE);
        rejects(1000, "\t\n", "12345678", SettlementPolicy.BANK_MESSAGE);
        rejects(1000, null, "12345678", SettlementPolicy.BANK_MESSAGE);
        rejects(1000, "가".repeat(31), "12345678", SettlementPolicy.BANK_MESSAGE);
        assertThat(ok(1000, "가".repeat(30), "12345678").bank()).hasSize(30);
        assertThat(ok(1000, "  국민은행 \n", "12345678").bank()).isEqualTo("국민은행");
        assertThat(ok(1000, "새마을 금고", "12345678").bank()).isEqualTo("새마을 금고");
    }

    @Test
    @DisplayName("계좌번호: 숫자와 하이픈만, 하이픈을 뺀 숫자가 8~20자리. 하이픈이 있어도 없어도 통과")
    void account_rules() {
        // 통과
        for (String good : new String[] {
                "12345678", "123456789012345678 90".replace(" ", ""), "123456-01-234567",
                "3333-01-1234567", "110-123-456789", "1002123456789", "1234-5678"}) {
            assertThatCode(() -> ok(1000, "국민은행", good)).doesNotThrowAnyException();
        }
        assertThat(ok(1000, "국민은행", " 123-456-789 ").account()).isEqualTo("123-456-789");
        // 거절: 자릿수
        for (String bad : new String[] {"1234567", "123-4567", "123456789012345678901", "-------", "-"}) {
            rejects(1000, "국민은행", bad, SettlementPolicy.ACCOUNT_MESSAGE);
        }
        // 거절: 빈 값, 공백, 문자 섞임
        for (String bad : new String[] {"", "   ", "abc12345678", "1234 5678 90", "12345678a", "123_456_789",
                "123.456.789", "１２３４５６７８", "123–456–789", "+82123456789"}) {
            rejects(1000, "국민은행", bad, SettlementPolicy.ACCOUNT_MESSAGE);
        }
        rejects(1000, "국민은행", null, SettlementPolicy.ACCOUNT_MESSAGE);
    }

    @Test
    @DisplayName("계좌번호: 숫자가 20자리여도 하이픈을 포함한 전체 길이가 40자를 넘으면 거절")
    void account_totalLengthCap() {
        String twentyDigits = "1".repeat(20);
        assertThatCode(() -> ok(1000, "국민은행", twentyDigits)).doesNotThrowAnyException();
        String manyHyphens = twentyDigits + "-".repeat(21);
        rejects(1000, "국민은행", manyHyphens, SettlementPolicy.ACCOUNT_MESSAGE);
    }

    @Test
    @DisplayName("검사 순서: 총액, 은행, 계좌 순으로 첫 위반만 알린다")
    void order_ofChecks() {
        rejects(0, "", "", SettlementPolicy.AMOUNT_MESSAGE);
        rejects(1000, "", "", SettlementPolicy.BANK_MESSAGE);
        rejects(1000, "국민은행", "", SettlementPolicy.ACCOUNT_MESSAGE);
    }

    @Test
    @DisplayName("메시지: 해요체 한글이고 계좌번호나 은행 입력값이 들어 있지 않다")
    void messages_areFixedKorean() {
        for (String m : new String[] {SettlementPolicy.AMOUNT_MESSAGE, SettlementPolicy.BANK_MESSAGE, SettlementPolicy.ACCOUNT_MESSAGE}) {
            assertThat(m).matches(".*(요|해요)\\.$");
        }
    }
}
