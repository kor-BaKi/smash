package com.smash.domain.duesround;

import org.springframework.data.jpa.repository.JpaRepository;

public interface DuesReminderLogRepository extends JpaRepository<DuesReminderLog, Long> {

    @org.springframework.transaction.annotation.Transactional
    void deleteByRoundId(Long roundId);
}
