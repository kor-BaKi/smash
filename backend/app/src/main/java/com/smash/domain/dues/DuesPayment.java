package com.smash.domain.dues;

import com.smash.domain.user.User;
import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Entity
@Table(name = "dues_payment",
        uniqueConstraints = @UniqueConstraint(columnNames = {"user_id"}))
// @deprecated 회비 회차(dues_round, /api/v1/admin/dues/rounds, /api/v1/me/dues)가 대체한다. 옛 앱 빌드가 이 API를 쓰므로 지우지 않는다 (앱이 모두 바뀐 뒤 정리).
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class DuesPayment {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Builder
    public DuesPayment(User user) {
        this.user = user;
    }
}