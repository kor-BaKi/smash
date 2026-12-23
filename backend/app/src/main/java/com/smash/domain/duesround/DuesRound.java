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
                     int baseFee, int perSessionFee) {
        this.name = name;
        this.startDate = startDate;
        this.endDate = endDate;
        this.dueDate = dueDate;
        this.baseFee = baseFee;
        this.perSessionFee = perSessionFee;
    }

    public void rename(String name) {
        this.name = name;
    }

    public void changeDueDate(LocalDate dueDate) {
        this.dueDate = dueDate;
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
