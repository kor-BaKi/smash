package com.smash.domain.participation;

import java.time.LocalDate;
import com.smash.domain.activity.Activity;
import com.smash.domain.user.User;
import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Entity
@Table(name = "participation",
        uniqueConstraints = {
                @UniqueConstraint(columnNames = {"activity_id", "user_id"}),
                @UniqueConstraint(
                        name = "uk_participation_user_carryover_target",
                        columnNames = {"user_id", "carryover_target_activity_id"}),
                @UniqueConstraint(
                        name = "uk_participation_user_carryover_date",
                        columnNames = {"user_id", "carryover_target_date"})
        })
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class Participation {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "activity_id", nullable = false)
    private Activity activity;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    private ParticipationType type;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "carryover_target_activity_id")
    private Activity carryoverTarget; // 이월에 쓴 날의 활동. 아직 활동이 만들어지지 않은 날을 썼으면 null

    // 이월에 쓴 날짜. 이월이면 항상 채운다 (이 열이 생기기 전의 기록만 null이고, 그때는 활동의 날짜가 쓴 날짜다).
    // 활동 id로 쓴 것과 날짜로 쓴 것이 같은 유니크 제약에 걸리게 해서 같은 날짜를 두 번 쓰지 못한다
    private LocalDate carryoverTargetDate;

    // 활동이 취소된 뒤 그 날짜를 다른 데 써서 내려놓은 이월의 원래 날짜와 활동. 내려놓으면 위 두 값을 비워 유니크 제약을 풀고 여기로 옮긴다.
    // 활동을 복구할 때 그 날짜가 비어 있으면 되돌려 놓는다. 값이 있는 채로 활동이 복구돼 있으면 되살아나지 않은 이월이다
    private LocalDate carryoverReleasedDate;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "carryover_released_activity_id")
    private Activity carryoverReleasedTarget;

    @Column(nullable = false, updatable = false)
    private LocalDateTime createdAt;

    private LocalDateTime updatedAt;

    @PrePersist // 처음 저장할 때 실행
    protected void onCreate() {
        this.createdAt = LocalDateTime.now();
    }

    @PreUpdate // 수정할 때마다 자동 실행
    protected void onUpdate() {
        this.updatedAt = LocalDateTime.now();
    }

    // 이동 방법
    @Column
    @Enumerated(EnumType.STRING)
    private TravelType travelType;

    @Builder
    public Participation(Activity activity, User user,
                         ParticipationType type, Activity carryoverTarget, LocalDate carryoverTargetDate) {
        this.activity = activity;
        this.user = user;
        updateType(type, carryoverTarget, carryoverTargetDate);
    }

    // 부원이 재응답할 때 사용 ex. 참여 -> 불참으로 변경. 이월이 아니면 쓴 날짜가 비워져 다시 쓸 수 있다
    public void updateType(ParticipationType type, Activity carryoverTarget, LocalDate carryoverTargetDate) {
        this.type = type;
        this.carryoverTarget = carryoverTarget;
        this.carryoverTargetDate = carryoverTargetDate != null || carryoverTarget == null
                ? carryoverTargetDate : carryoverTarget.getActivityDate();
        this.carryoverReleasedDate = null;
        this.carryoverReleasedTarget = null;
    }

    /** 이월에 쓴 날짜를 내려놓는다. 원래 날짜와 활동은 남겨 둔다 */
    public void releaseCarryover() {
        LocalDate used = usedCarryoverDate();
        if (used == null) {
            return;
        }
        this.carryoverReleasedDate = used;
        this.carryoverReleasedTarget = this.carryoverTarget;
        this.carryoverTargetDate = null;
        this.carryoverTarget = null;
    }

    /** 내려놓은 날짜를 다시 쓴다 */
    public void reclaimCarryover() {
        if (type != ParticipationType.CARRYOVER || carryoverReleasedDate == null) {
            return;
        }
        this.carryoverTargetDate = this.carryoverReleasedDate;
        this.carryoverTarget = this.carryoverReleasedTarget;
        this.carryoverReleasedDate = null;
        this.carryoverReleasedTarget = null;
    }

    /** 이 이월이 쓰고 있거나 내려놓은 날짜 (이월이 아니면 null) */
    public LocalDate claimedCarryoverDate() {
        return type == ParticipationType.CARRYOVER && carryoverReleasedDate != null
                ? carryoverReleasedDate : usedCarryoverDate();
    }

    /** 복구된 활동에서 되살아나지 않은 이월인가. 응답이 없는 것과 같게 다룬다 */
    public boolean isNotRevived() {
        return type == ParticipationType.CARRYOVER && carryoverReleasedDate != null && !activity.isCancelled();
    }

    /** 이월에 쓴 날짜 (이월이 아니면 null) */
    public LocalDate usedCarryoverDate() {
        if (type != ParticipationType.CARRYOVER) {
            return null;
        }
        return carryoverTargetDate != null || carryoverTarget == null
                ? carryoverTargetDate : carryoverTarget.getActivityDate();
    }

    public void updateTravelType(TravelType travelType) {
        this.travelType = travelType;
    }
}