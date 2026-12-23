package com.smash.domain.duesround;

import com.smash.domain.group.DayOfWeek;
import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

/** 회차의 요일별 금액. sessionCount는 계산된 횟수이고, amount는 임원이 고칠 수 있다 (고쳐도 sessionCount는 그대로) */
@Entity
@Table(name = "dues_round_amount",
        uniqueConstraints = @UniqueConstraint(
                name = "uk_dues_round_amount_round_day", columnNames = {"round_id", "day_of_week"}))
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class DuesRoundAmount {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private Long roundId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 3)
    private DayOfWeek dayOfWeek;

    @Column(nullable = false)
    private int sessionCount;

    @Column(nullable = false)
    private int amount;

    @Builder
    public DuesRoundAmount(Long roundId, DayOfWeek dayOfWeek, int sessionCount, int amount) {
        this.roundId = roundId;
        this.dayOfWeek = dayOfWeek;
        this.sessionCount = sessionCount;
        this.amount = amount;
    }

    public void changeAmount(int amount) {
        this.amount = amount;
    }

    public void recount(int sessionCount, int amount) {
        this.sessionCount = sessionCount;
        this.amount = amount;
    }
}
