package com.smash.domain.duesround;

import com.smash.common.crypto.AccountNumberConverter;
import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

/**
 * 조 회비 계좌. 계좌번호는 금융 정보라서 DB에 AES-GCM으로 암호화해 저장한다 (AccountNumberConverter, 택시 정산과 같은 방식).
 * toString을 만들지 않는다 (Lombok @ToString/@Data 금지): 로그에 값이 남지 않게.
 */
@Entity
@Table(name = "group_account",
        uniqueConstraints = @UniqueConstraint(name = "uk_group_account_group", columnNames = {"group_id"}))
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class GroupAccount {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private Long groupId;

    @Column(nullable = false, length = 30)
    private String bankName;

    @Convert(converter = AccountNumberConverter.class)
    @Column(nullable = false)
    private String accountNumber; // DB에는 암호화되어 저장 (평문 최대 30자 → 암호문은 그보다 길어서 길이 기본값 255)

    @Column(nullable = false, length = 30)
    private String accountHolder;

    private Long updatedByUserId;

    @Column(nullable = false)
    private LocalDateTime updatedAt;

    @PrePersist
    @PreUpdate
    protected void touch() {
        this.updatedAt = LocalDateTime.now();
    }

    @Builder
    public GroupAccount(Long groupId, String bankName, String accountNumber, String accountHolder,
                        Long updatedByUserId) {
        this.groupId = groupId;
        this.bankName = bankName;
        this.accountNumber = accountNumber;
        this.accountHolder = accountHolder;
        this.updatedByUserId = updatedByUserId;
    }

    public void update(String bankName, String accountNumber, String accountHolder, Long updatedByUserId) {
        this.bankName = bankName;
        this.accountNumber = accountNumber;
        this.accountHolder = accountHolder;
        this.updatedByUserId = updatedByUserId;
    }
}
