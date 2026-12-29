package com.smash.domain.duesround;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import jakarta.persistence.LockModeType;

public interface DuesRoundRepository extends JpaRepository<DuesRound, Long> {

    // 회차를 쓰는 요청의 첫 조회. 겹친 요청이 차례로 검사하게 한다 (줄이 하나도 없으면 한쪽이 교착으로 실패하고 409가 된다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM DuesRound e ORDER BY e.id")
    List<DuesRound> findAllForUpdate();


    List<DuesRound> findAllByOrderByStartDateDescIdDesc();

    // 기간이 [start, end]와 하루라도 겹치는 회차
    @Query("SELECT r FROM DuesRound r WHERE r.startDate <= :end AND r.endDate >= :start ORDER BY r.startDate ASC")
    List<DuesRound> findOverlapping(@Param("start") LocalDate start, @Param("end") LocalDate end);

    // 종료일이 date보다 앞선 회차 중 가장 늦은 것 (직전 회차)
    Optional<DuesRound> findFirstByEndDateBeforeOrderByEndDateDesc(LocalDate date);

    List<DuesRound> findByDueDate(LocalDate dueDate);

    // 시작 알림을 보낸 적 없고 기한이 안 지난 회차. 납부가 시작됐는지는 DuesRound.collectionStarted로 본다.
    // 납부 시작일이 NULL인 회차(옛 서버가 만든 것)는 만들 때 이미 알렸으므로 뺀다
    @Query("SELECT r FROM DuesRound r WHERE r.payStartDate IS NOT NULL AND r.dueDate >= :today " +
            "AND NOT EXISTS (SELECT 1 FROM DuesReminderLog l WHERE l.roundId = r.id " +
            "AND l.kind = com.smash.domain.duesround.ReminderKind.START) ORDER BY r.id ASC")
    List<DuesRound> findStartNoticePending(@Param("today") LocalDate today);
}
