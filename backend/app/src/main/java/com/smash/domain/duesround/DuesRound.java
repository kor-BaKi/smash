package com.smash.domain.duesround;

import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;

/** 회비 회차: 기간(양 끝 포함), 납부 기한, 기본 행사비, 1회 체육관비 */
@Entity
@Table(name = "dues_round")
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class DuesRound {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false, length = 30)
    private String name;

    @Column(nullable = false)
    private LocalDate startDate;

    @Column(nullable = false)
    private LocalDate endDate;

    @Column(nullable = false)
    private LocalDate dueDate;

    /**
     * 납부 시작일. 이날부터 부원에게 보이고 걷기 시작한다.
     * NULL은 이 칸이 생기기 전의 서버가 만든 회차다: 만든 날 바로 걷기 시작했고 시작 알림도 그때 나갔다
     */
    @Column
    private LocalDate payStartDate;

    @Column(nullable = false)
    private int baseFee;

    @Column(nullable = false)
    private int perSessionFee;

    @Column(nullable = false, updatable = false)
    private LocalDateTime createdAt;

    @PrePersist
    protected void onCreate() {
        this.createdAt = LocalDateTime.now();
    }

    @Builder
    public DuesRound(String name, LocalDate startDate, LocalDate endDate, LocalDate dueDate,
                     LocalDate payStartDate, int baseFee, int perSessionFee) {
        this.name = name;
        this.startDate = startDate;
        this.endDate = endDate;
        this.dueDate = dueDate;
        this.payStartDate = payStartDate;
        this.baseFee = baseFee;
        this.perSessionFee = perSessionFee;
    }

    public void rename(String name) {
        this.name = name;
    }

    public void changeDueDate(LocalDate dueDate) {
        this.dueDate = dueDate;
    }

    /** 납부 시작 전에만 쓴다 (서비스가 검사) */
    public void changePayStartDate(LocalDate payStartDate) {
        this.payStartDate = payStartDate;
    }

    /** 응답과 비교에 쓰는 납부 시작일: 칸이 비어 있으면(옛 서버가 만든 회차) 만든 날 */
    public LocalDate effectivePayStartDate() {
        return payStartDate != null ? payStartDate : createdAt.toLocalDate();
    }

    /** 납부가 시작됐는가 (오늘 >= 납부 시작일). 이 판정은 여기 한 곳에만 둔다 */
    public boolean collectionStarted(LocalDate today) {
        return payStartDate == null || !today.isBefore(payStartDate);
    }

    /** 시작 전 회차에서만 쓴다 (서비스가 검사) */
    public void changePeriod(LocalDate startDate, LocalDate endDate, int baseFee, int perSessionFee) {
        this.startDate = startDate;
        this.endDate = endDate;
        this.baseFee = baseFee;
        this.perSessionFee = perSessionFee;
    }

    public boolean contains(LocalDate date) {
        return !date.isBefore(startDate) && !date.isAfter(endDate);
    }
}
