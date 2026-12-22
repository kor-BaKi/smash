package com.smash.domain.semester;

import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;

/**
 * 학기. 날짜는 양 끝을 포함한다 (시작일과 종강일이 모두 그 학기에 든다. FreePeriod와 같은 규칙).
 * 활동은 학기 안에서만 만들어진다 (등록된 학기가 하나도 없으면 제한하지 않는다: SemesterService.isActivityDay).
 */
@Entity
@Table(name = "semester")
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class Semester {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private LocalDate startDate;

    @Column(nullable = false)
    private LocalDate endDate;

    @Column(nullable = false, updatable = false)
    private LocalDateTime createdAt;

    @PrePersist
    protected void onCreate() {
        this.createdAt = LocalDateTime.now();
    }

    @Builder
    public Semester(LocalDate startDate, LocalDate endDate) {
        this.startDate = startDate;
        this.endDate = endDate;
    }

    public void update(LocalDate startDate, LocalDate endDate) {
        this.startDate = startDate;
        this.endDate = endDate;
    }

    public boolean contains(LocalDate date) {
        return !date.isBefore(startDate) && !date.isAfter(endDate);
    }
}
