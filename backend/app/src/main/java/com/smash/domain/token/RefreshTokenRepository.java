package com.smash.domain.token;

import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Optional;

public interface RefreshTokenRepository extends JpaRepository<RefreshToken, Long> {

    Optional<RefreshToken> findByUserId(Long userId);

    Optional<RefreshToken> findByToken(String token);

    // 기기 토큰을 저장할 때 지금 로그인을 확인한다. 잠그고 읽는다: 먼저 그냥 읽으면 뒤의 쓰기에서 MariaDB가 1020 오류를 낼 수 있다
    @Lock(LockModeType.PESSIMISTIC_READ)
    @Query("SELECT r FROM RefreshToken r WHERE r.userId = :userId")
    Optional<RefreshToken> findByUserIdForShare(@Param("userId") Long userId);

    // 로그아웃시 토큰 삭제. 먼저 읽고 지우면 로그아웃이 겹칠 때 MariaDB가 1020 오류를 내므로 한 문장으로 지운다 (이미 없으면 0건)
    @Modifying
    @Query("DELETE FROM RefreshToken r WHERE r.userId = :userId")
    void deleteByUserId(@Param("userId") Long userId);

}
