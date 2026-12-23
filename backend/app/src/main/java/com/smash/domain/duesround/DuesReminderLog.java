package com.smash.domain.duesround;

import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;

/**
 * 회비 푸시 발송 기록. 같은 회차, 종류, 범위, 날짜는 한 번만 (유니크 제약이 중복 발송을 막는다).
 * 시작 알림(START)은 날짜와 상관없이 회차당 한 번이라, 보내기 전에 기록이 있는지도 본다
 */
@Entity
@Table(name = "dues_reminder_log",
        uniqueConstraints = @UniqueConstraint(
                name = "uk_dues_reminder_log_round_kind_scope_date",
                columnNames = {"round_id", "kind", "scope_key", "sent_date"}))
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class DuesReminderLog {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private Long roundId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private ReminderKind kind;

    /** "ALL" 또는 조 id 문자열 */
    @Column(nullable = false, length = 20)
    private String scopeKey;

    @Column(nullable = false)
    private LocalDate sentDate;

    @Column(nullable = false)
    private int sentCount;

    @Column(nullable = false, updatable = false)
    private LocalDateTime createdAt;

    @PrePersist
    protected void onCreate() {
        this.createdAt = LocalDateTime.now();
    }

    @Builder
    public DuesReminderLog(Long roundId, ReminderKind kind, String scopeKey, LocalDate sentDate) {
        this.roundId = roundId;
        this.kind = kind;
        this.scopeKey = scopeKey;
        this.sentDate = sentDate;
    }

    public void recordSent(int count) {
        this.sentCount = count;
    }
}
