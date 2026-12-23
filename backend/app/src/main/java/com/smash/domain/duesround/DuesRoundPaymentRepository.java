package com.smash.domain.duesround;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface DuesRoundPaymentRepository extends JpaRepository<DuesRoundPayment, Long> {

    List<DuesRoundPayment> findByRoundId(Long roundId);

    List<DuesRoundPayment> findByUserId(Long userId);

    Optional<DuesRoundPayment> findByRoundIdAndUserId(Long roundId, Long userId);

    @org.springframework.transaction.annotation.Transactional
    void deleteByRoundId(Long roundId);

    // 단계를 올린다 (한 문장으로 처리해서, 동시에 들어온 낮은 단계 요청이 높은 단계를 덮어쓰지 못한다).
    // lower에 든 단계일 때만 바꾸고, 바꿀 때 되돌림 표시를 지운다. 바꾼 행 수를 돌려준다
    @Transactional
    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE DuesRoundPayment p SET p.level = :level, p.revertedAt = NULL, p.updatedByUserId = :actor, " +
            "p.updatedAt = :now WHERE p.roundId = :roundId AND p.userId = :userId AND p.level IN :lower")
    int raise(@Param("roundId") Long roundId, @Param("userId") Long userId,
              @Param("level") DuesLevel level, @Param("lower") Collection<DuesLevel> lower,
              @Param("actor") Long actor, @Param("now") LocalDateTime now);

    // 임원이 미납으로 되돌린다: NONE이 아닐 때만 바꾸고 되돌린 시각을 남긴다
    @Transactional
    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE DuesRoundPayment p SET p.level = com.smash.domain.duesround.DuesLevel.NONE, " +
            "p.revertedAt = :now, p.updatedByUserId = :admin, p.updatedAt = :now " +
            "WHERE p.roundId = :roundId AND p.userId = :userId AND p.level <> com.smash.domain.duesround.DuesLevel.NONE")
    int revert(@Param("roundId") Long roundId, @Param("userId") Long userId,
               @Param("admin") Long admin, @Param("now") LocalDateTime now);
}
