package com.smash.api.duesround;

import com.smash.common.exception.BusinessException;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/** 조 계좌 등록과 보안 (진짜 DB) */
class GroupAccountIntegrationTest extends DuesTestBase {

    private GroupAccountRequest req(String bank, String number, String holder) {
        GroupAccountRequest r = new GroupAccountRequest();
        r.setBankName(bank);
        r.setAccountNumber(number);
        r.setAccountHolder(holder);
        return r;
    }

    @Test
    @DisplayName("목록: 모든 조가 나오고 등록 여부가 표시된다")
    void list_registrationStatus() {
        Group a = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        group(DayOfWeek.MON, TimeSlot.SLOT_15_17);
        accountService.put(a.getId(), req("토스뱅크", "1002-123-456789", "김회계"), 5L);

        var list = accountService.list();

        assertThat(list).hasSize(2);
        assertThat(list.get(0).isRegistered()).isTrue();
        assertThat(list.get(0).getAccountNumber()).isEqualTo("1002-123-456789");
        assertThat(list.get(1).isRegistered()).isFalse();
        assertThat(list.get(1).getAccountNumber()).isNull();
    }

    @Test
    @DisplayName("저장: 공백을 지우고 저장하고, 다시 저장하면 수정된다 (조당 한 행)")
    void put_stripsWhitespace_andUpdates() {
        Group a = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);

        var first = accountService.put(a.getId(), req(" 토스뱅크 ", " 1002 123 456789 ", " 김회계 "), 5L);
        var second = accountService.put(a.getId(), req("국민", "123-456-7890", "이회계"), 6L);

        assertThat(first.getAccountNumber()).isEqualTo("1002123456789");
        assertThat(first.getBankName()).isEqualTo("토스뱅크");
        assertThat(second.getBankName()).isEqualTo("국민");
        assertThat(accountRepository.count()).isEqualTo(1);
        assertThat(accountRepository.findByGroupId(a.getId()).orElseThrow().getUpdatedByUserId()).isEqualTo(6L);
    }

    @Test
    @DisplayName("검증: 계좌번호는 숫자와 하이픈 8~30자, 은행과 예금주는 1~30자. 메시지에 계좌번호 값이 없다")
    void put_validation_andNoLeakInMessage() {
        Group a = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        String secret = "12ab34cd56";

        Throwable bad = catchThrowable(() -> accountService.put(a.getId(), req("은행", secret, "예금주"), 1L));
        assertThat(bad).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) bad).getCode()).isEqualTo("INVALID_INPUT");
        assertThat(bad.getMessage()).doesNotContain(secret);

        assertThat(catchThrowable(() -> accountService.put(a.getId(), req("은행", "1234567", "예금주"), 1L)))
                .isInstanceOf(BusinessException.class); // 7자
        assertThat(catchThrowable(() -> accountService.put(a.getId(), req("은행", "1".repeat(31), "예금주"), 1L)))
                .isInstanceOf(BusinessException.class);
        assertThat(catchThrowable(() -> accountService.put(a.getId(), req("", "12345678", "예금주"), 1L)))
                .isInstanceOf(BusinessException.class);
        assertThat(catchThrowable(() -> accountService.put(a.getId(), req("은행", "12345678", "가".repeat(31)), 1L)))
                .isInstanceOf(BusinessException.class);
        assertThat(catchThrowable(() -> accountService.put(a.getId(), req("은행", null, "예금주"), 1L)))
                .isInstanceOf(BusinessException.class);

        assertThat(accountService.put(a.getId(), req("은행", "12345678", "예금주"), 1L).isRegistered()).isTrue();
        assertThat(accountService.put(a.getId(), req("은행", "1".repeat(30), "예금주"), 1L).isRegistered()).isTrue();
    }

    @Test
    @DisplayName("없는 조는 RESOURCE_NOT_FOUND")
    void put_unknownGroup() {
        Throwable t = catchThrowable(() -> accountService.put(999L, req("은행", "12345678", "예금주"), 1L));
        assertThat(((BusinessException) t).getCode()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("DB에는 암호화돼서 저장되고(평문이 없다), 읽으면 원래 값이다")
    void storedEncrypted() {
        Group a = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        accountService.put(a.getId(), req("은행", "1002-123-456789", "예금주"), 1L);

        Object raw = em.createNativeQuery("select account_number from group_account").getSingleResult();

        assertThat(raw.toString()).startsWith("enc:").doesNotContain("1002");
        assertThat(accountRepository.findByGroupId(a.getId()).orElseThrow().getAccountNumber()).isEqualTo("1002-123-456789");
    }

    @Test
    @DisplayName("엔티티와 요청 객체의 toString에 계좌번호가 없다")
    void toStringHasNoNumber() {
        Group a = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        var r = req("은행", "1002-123-456789", "예금주");
        accountService.put(a.getId(), r, 1L);

        assertThat(r.toString()).doesNotContain("1002-123-456789");
        assertThat(accountRepository.findByGroupId(a.getId()).orElseThrow().toString()).doesNotContain("1002-123-456789");
    }
}
