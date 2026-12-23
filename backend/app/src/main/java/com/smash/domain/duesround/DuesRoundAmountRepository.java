package com.smash.domain.duesround;

import com.smash.domain.group.DayOfWeek;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Collection;
import java.util.List;

public interface DuesRoundAmountRepository extends JpaRepository<DuesRoundAmount, Long> {

    List<DuesRoundAmount> findByRoundId(Long roundId);

    List<DuesRoundAmount> findByRoundIdIn(Collection<Long> roundIds);

    List<DuesRoundAmount> findByDayOfWeek(DayOfWeek dayOfWeek);

    @org.springframework.transaction.annotation.Transactional
    void deleteByRoundId(Long roundId);
}
