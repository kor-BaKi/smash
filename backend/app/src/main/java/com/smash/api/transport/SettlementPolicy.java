package com.smash.api.transport;

import com.smash.common.exception.BusinessException;

/**
 * 택시 정산 등록 입력 규칙 (한 곳).
 *
 * 앱(frontend settlement_math.dart)이 이미 같은 규칙으로 먼저 검사한다: 총액 1원 이상, 계좌번호는 숫자와 하이픈만이고
 * 하이픈을 뺀 자릿수가 8~20, 은행명 필수. 서버는 앱의 정상 값을 거절하지 않도록 상한을 앱보다 느슨하게 둔다
 * (앱 총액 상한은 1,000,000원, 서버는 {@link #MAX_TOTAL_AMOUNT}).
 * 위반은 다른 입력 검증과 같은 INVALID_INPUT(400)이다.
 *
 * 앞뒤 공백은 지우고 검사하고 저장한다 (앱은 앞뒤 공백을 지우고 보낸다). 가운데 공백이나 문자가 섞인 계좌번호는 거절한다.
 */
public final class SettlementPolicy {

    public static final int MIN_TOTAL_AMOUNT = 1;
    public static final int MAX_TOTAL_AMOUNT = 10_000_000;
    public static final int MAX_BANK_LENGTH = 30;
    public static final int MIN_ACCOUNT_DIGITS = 8;
    public static final int MAX_ACCOUNT_DIGITS = 20;
    /** 하이픈을 포함한 계좌번호 전체 길이 상한 */
    public static final int MAX_ACCOUNT_LENGTH = 40;

    public static final String AMOUNT_MESSAGE = "총 금액은 1원 이상 10,000,000원 이하로 입력해 주세요.";
    public static final String BANK_MESSAGE = "은행 이름을 30자 이내로 입력해 주세요.";
    public static final String ACCOUNT_MESSAGE = "계좌번호는 숫자와 하이픈(-)만 쓰고, 숫자는 8자리 이상 20자리 이하여야 해요.";

    private SettlementPolicy() {}

    /** 검증을 통과한 값 (공백을 지운 은행명과 계좌번호) */
    public record Validated(int totalAmount, String bank, String account) {}

    /** 규칙을 지켰으면 정리된 값을, 어겼으면 INVALID_INPUT BusinessException을 던진다 */
    public static Validated validate(Integer totalAmount, String bank, String account) {
        if (totalAmount == null || totalAmount < MIN_TOTAL_AMOUNT || totalAmount > MAX_TOTAL_AMOUNT) {
            throw invalid(AMOUNT_MESSAGE);
        }
        String trimmedBank = bank == null ? "" : bank.trim();
        if (trimmedBank.isEmpty() || trimmedBank.length() > MAX_BANK_LENGTH) {
            throw invalid(BANK_MESSAGE);
        }
        String trimmedAccount = account == null ? "" : account.trim();
        if (!isValidAccount(trimmedAccount)) {
            throw invalid(ACCOUNT_MESSAGE);
        }
        return new Validated(totalAmount, trimmedBank, trimmedAccount);
    }

    /** 숫자와 하이픈만 있고, 하이픈을 뺀 숫자가 8~20자리 */
    public static boolean isValidAccount(String account) {
        if (account == null || account.isEmpty() || account.length() > MAX_ACCOUNT_LENGTH) return false;
        int digits = 0;
        for (int i = 0; i < account.length(); i++) {
            char c = account.charAt(i);
            if (c >= '0' && c <= '9') {
                digits++;
            } else if (c != '-') {
                return false;
            }
        }
        return digits >= MIN_ACCOUNT_DIGITS && digits <= MAX_ACCOUNT_DIGITS;
    }

    private static BusinessException invalid(String message) {
        return new BusinessException("INVALID_INPUT", message);
    }
}
