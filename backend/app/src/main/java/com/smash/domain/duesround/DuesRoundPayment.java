package com.smash.domain.duesround;

import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

/** 회차별 부원 상태. 기록이 없거나 NONE이면 미납이다 */
@Entity
@Table(name = "dues_round_payment",
        uniqueConstraints = @UniqueConstraint(
                name = "uk_dues_round_payment_round_user", columnNames = {"round_id", "user_id"}),
        indexes = @Index(name = "idx_dues_round_payment_user", columnList = "user_id"))
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class DuesRoundPayment {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private Long roundId;

    @Column(nullable = false)
    private Long userId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private DuesLevel level;

    /** 임원이 미납으로 되돌린 시각. 부원이 다시 opened/confirm하면 지워진다 */
    private LocalDateTime revertedAt;

    private Long updatedByUserId;

    @Column(nullable = false)
    private LocalDateTime updatedAt;

    @Column(nullable = false, updatable = false)
    private LocalDateTime createdAt;

    @PrePersist
    protected void onCreate() {
        LocalDateTime now = LocalDateTime.now();
        this.createdAt = now;
        this.updatedAt = now;
    }

    @PreUpdate
    protected void onUpdate() {
        this.updatedAt = LocalDateTime.now();
    }

    @Builder
    public DuesRoundPayment(Long roundId, Long userId, DuesLevel level, Long updatedByUserId) {
        this.roundId = roundId;
        this.userId = userId;
        this.level = level == null ? DuesLevel.NONE : level;
        this.updatedByUserId = updatedByUserId;
    }

    /** 단계를 올린다 (같거나 낮은 단계로는 안 내려간다). 올렸으면 true. 올릴 때 되돌림 표시를 지운다 */
    public boolean raiseTo(DuesLevel target, Long actorUserId) {
        if (target.rank() <= level.rank()) {
            return false;
        }
        this.level = target;
        this.revertedAt = null;
        this.updatedByUserId = actorUserId;
        return true;
    }

    /** 임원이 미납으로 되돌린다. 이미 NONE이면 그대로 둔다 (reverted_at도 바꾸지 않는다). 바꿨으면 true */
    public boolean revert(Long adminUserId, LocalDateTime now) {
        if (level == DuesLevel.NONE) {
            return false;
        }
        this.level = DuesLevel.NONE;
        this.revertedAt = now;
        this.updatedByUserId = adminUserId;
        return true;
    }
}
