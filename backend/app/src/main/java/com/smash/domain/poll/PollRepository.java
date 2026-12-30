package com.smash.domain.poll;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;
import com.smash.domain.user.User;
import jakarta.persistence.LockModeType;

public interface PollRepository extends JpaRepository<Poll, Long> {

    List<Poll> findByCreatedByAndTitleAndCreatedAtAfter(User createdBy, String title, LocalDateTime after);


    // 투표를 쓰는 요청의 첫 조회. 겹친 요청은 앞 요청이 끝난 뒤의 값을 읽는다 (먼저 읽고 나중에 바꾸면 MariaDB가 1020 오류를 낸다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM Poll e WHERE e.id = :id")
    Optional<Poll> findByIdForUpdate(@Param("id") Long id);

    List<Poll> findAllByOrderByCreatedAtDesc();

    // 진행 중인 투표 (Poll.isExpired()의 반대: 수동 종료가 아니고, 마감 시각이 없거나 아직 지나지 않음)
    @Query("SELECT p FROM Poll p WHERE p.isClosed = false " +
            "AND (p.closedAt IS NULL OR p.closedAt >= :now) " +
            "ORDER BY p.createdAt DESC")
    List<Poll> findOpenOrderByCreatedAtDesc(@Param("now") LocalDateTime now);
}