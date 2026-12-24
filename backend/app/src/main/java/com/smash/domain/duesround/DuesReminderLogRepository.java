package com.smash.domain.duesround;

import java.time.LocalDate;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

public interface DuesReminderLogRepository extends JpaRepository<DuesReminderLog, Long> {

    boolean existsByRoundIdAndKind(Long roundId, ReminderKind kind);

    boolean existsByRoundIdAndKindAndSentDate(Long roundId, ReminderKind kind, LocalDate sentDate);

    @Transactional
    void deleteByRoundId(Long roundId);

    /** 발송이 끝난 뒤 보낸 인원만 고친다. 그사이 회차와 기록이 지워졌으면 아무 일도 하지 않는다 */
    @Modifying
    @Transactional
    @Query("UPDATE DuesReminderLog l SET l.sentCount = :count WHERE l.id = :id")
    int updateSentCount(@Param("id") Long id, @Param("count") int count);
}
