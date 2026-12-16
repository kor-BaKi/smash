package com.smash.domain.application;

import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;

/*
    지원 폼 자체를 저장하는 테이블
    학기마다 새로운 폼을 만들 수 있음
 */

@Entity
@Table(name = "application_form")
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class ApplicationForm { // 설문 폼

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private boolean isActive; // 폼 활성화 상태

    @Column
    private LocalDateTime startDate;

    @Column
    private LocalDateTime endDate;

    @Column(nullable = false, updatable = false)
    private LocalDateTime createdAt;

    @PrePersist
    protected void onCreate() {
        this.createdAt = LocalDateTime.now();
    }

    @Builder
    public ApplicationForm(boolean isActive, LocalDateTime startDate, LocalDateTime endDate) {
        this.isActive = isActive;
        this.startDate = startDate;
        this.endDate = endDate;
    }

    /** 지금 접수를 받을 수 있는 상태인가, 아니라면 왜인가 */
    public enum Availability {
        OPEN,        // 받는 중
        INACTIVE,    // 임원이 접수를 꺼 둠 (isActive=false)
        NOT_STARTED, // 시작 시각 전
        ENDED        // 마감 시각이 지남 (마감 시각 정각도 지난 것으로 본다)
    }

    /**
     * [now] 시각의 접수 상태. isActive가 꺼져 있으면 기간 안이어도 닫힘이고, 켜져 있어도 기간 밖이면 닫힘이다.
     * 시작 시각은 정각부터 열림(이상), 마감 시각은 정각부터 닫힘(미만). 시작이나 마감이 없으면 그쪽은 검사하지 않는다.
     * isActive 값은 바꾸지 않는다 (서버가 자동으로 접수를 켜고 끄지 않는다)
     */
    public Availability availabilityAt(LocalDateTime now) {
        if (!isActive) return Availability.INACTIVE;
        if (startDate != null && now.isBefore(startDate)) return Availability.NOT_STARTED;
        if (endDate != null && !now.isBefore(endDate)) return Availability.ENDED;
        return Availability.OPEN;
    }

    public boolean isAcceptingAt(LocalDateTime now) {
        return availabilityAt(now) == Availability.OPEN;
    }

    public void toggle(boolean isActive) { // 토글로 활성화 비활성화 가능
        this.isActive = isActive;
    }

    public void updatePeriod(LocalDateTime startDate, LocalDateTime endDate) { // 설문 기간 변경
        this.startDate = startDate;
        this.endDate = endDate;
    }
}
