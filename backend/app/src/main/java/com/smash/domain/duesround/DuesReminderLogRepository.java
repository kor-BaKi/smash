package com.smash.domain.duesround;

import java.time.LocalDate;

import org.springframework.data.jpa.repository.JpaRepository;

public interface DuesReminderLogRepository extends JpaRepository<DuesReminderLog, Long> {

    boolean existsByRoundIdAndKind(Long roundId, ReminderKind kind);

    boolean existsByRoundIdAndKindAndSentDate(Long roundId, ReminderKind kind, LocalDate sentDate);

    @org.springframework.transaction.annotation.Transactional
    void deleteByRoundId(Long roundId);
}
