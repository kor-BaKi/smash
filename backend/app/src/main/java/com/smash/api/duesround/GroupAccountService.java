package com.smash.api.duesround;

import com.smash.common.exception.BusinessException;
import com.smash.domain.duesround.GroupAccount;
import com.smash.domain.duesround.GroupAccountRepository;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;

import com.smash.api.duesround.DuesRoundResponses.AccountView;

/**
 * 조 회비 계좌 (임원 누구나 등록과 수정).
 * 계좌번호는 금융 정보다: 오류 메시지와 로그에 값을 넣지 않는다.
 */
@Service
@RequiredArgsConstructor
public class GroupAccountService {

    static final int MAX_TEXT = 30;
    private static final Pattern NUMBER = Pattern.compile("[0-9-]{8,30}");

    private final GroupAccountRepository accountRepository;
    private final GroupRepository groupRepository;

    @Transactional(readOnly = true)
    public List<AccountView> list() {
        Map<Long, GroupAccount> byGroup = new HashMap<>();
        for (GroupAccount a : accountRepository.findAll()) {
            byGroup.put(a.getGroupId(), a);
        }
        return groupRepository.findAllOrderByDayOfWeek().stream()
                .map(g -> view(g, byGroup.get(g.getId())))
                .toList();
    }

    @Transactional
    public AccountView put(Long groupId, GroupAccountRequest request, Long adminUserId) {
        Group group = groupRepository.findByIdForUpdate(groupId) // 처음 등록이 겹쳐도 차례로
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "조를 찾을 수 없습니다."));

        String bank = text(request.getBankName(), "은행");
        String holder = text(request.getAccountHolder(), "예금주");
        String number = request.getAccountNumber() == null ? "" : request.getAccountNumber().replaceAll("\\s+", "");
        if (!NUMBER.matcher(number).matches()) {
            // 값은 메시지에 넣지 않는다
            throw new BusinessException("INVALID_INPUT", "계좌번호는 숫자와 하이픈만 8자 이상 30자 이하로 입력해 주세요.");
        }

        GroupAccount account = accountRepository.findByGroupId(groupId).orElse(null);
        if (account == null) {
            account = accountRepository.save(GroupAccount.builder().groupId(groupId).bankName(bank)
                    .accountNumber(number).accountHolder(holder).updatedByUserId(adminUserId).build());
        } else {
            account.update(bank, number, holder, adminUserId);
        }
        return view(group, account);
    }

    private static String text(String value, String label) {
        String trimmed = value == null ? "" : value.trim();
        if (trimmed.isEmpty() || trimmed.length() > MAX_TEXT) {
            throw new BusinessException("INVALID_INPUT", label + "은(는) 1자 이상 " + MAX_TEXT + "자 이하로 입력해 주세요.");
        }
        return trimmed;
    }

    private static AccountView view(Group g, GroupAccount a) {
        return AccountView.builder()
                .groupId(g.getId()).dayOfWeek(g.getDayOfWeek()).timeSlot(g.getTimeSlot())
                .registered(a != null)
                .bankName(a == null ? null : a.getBankName())
                .accountNumber(a == null ? null : a.getAccountNumber())
                .accountHolder(a == null ? null : a.getAccountHolder())
                .build();
    }
}
