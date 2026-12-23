package com.smash.domain.duesround;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

public interface DuesRoundRepository extends JpaRepository<DuesRound, Long> {

    List<DuesRound> findAllByOrderByStartDateDescIdDesc();

    // 기간이 [start, end]와 하루라도 겹치는 회차
    @Query("SELECT r FROM DuesRound r WHERE r.startDate <= :end AND r.endDate >= :start ORDER BY r.startDate ASC")
    List<DuesRound> findOverlapping(@Param("start") LocalDate start, @Param("end") LocalDate end);

    // 종료일이 date보다 앞선 회차 중 가장 늦은 것 (직전 회차)
    Optional<DuesRound> findFirstByEndDateBeforeOrderByEndDateDesc(LocalDate date);

    List<DuesRound> findByDueDate(LocalDate dueDate);
}
