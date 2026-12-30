package com.smash.domain.activity;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.List;
import jakarta.persistence.LockModeType;

public interface FreePeriodRepository extends JpaRepository<FreePeriod, Long> {

    // 자유활동 기간을 쓰는 요청의 첫 조회. 겹친 요청이 차례로 검사하게 한다 (줄이 하나도 없으면 한쪽이 교착으로 실패하고 409가 된다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM FreePeriod e ORDER BY e.id")
    List<FreePeriod> findAllForUpdate();


    // 기간이 [start, end] 와 하루라도 겹치는 자유 활동 기간
    @Query("SELECT f FROM FreePeriod f " +
            "WHERE f.startDate <= :end AND f.endDate >= :start " +
            "ORDER BY f.startDate ASC")
    List<FreePeriod> findOverlapping(
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);
}
