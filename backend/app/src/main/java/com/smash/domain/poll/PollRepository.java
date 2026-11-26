package com.smash.domain.poll;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;

public interface PollRepository extends JpaRepository<Poll, Long> {
    List<Poll> findAllByOrderByCreatedAtDesc();

    // 진행 중인 투표 (Poll.isExpired()의 반대: 수동 종료가 아니고, 마감 시각이 없거나 아직 지나지 않음)
    @Query("SELECT p FROM Poll p WHERE p.isClosed = false " +
            "AND (p.closedAt IS NULL OR p.closedAt >= :now) " +
            "ORDER BY p.createdAt DESC")
    List<Poll> findOpenOrderByCreatedAtDesc(@Param("now") LocalDateTime now);
}