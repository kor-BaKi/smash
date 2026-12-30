package com.smash.domain.schedule;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;
import com.smash.domain.user.User;
import jakarta.persistence.LockModeType;

public interface ScheduleRepository extends JpaRepository<Schedule, Long> {

    List<Schedule> findByCreatedByAndTitleAndDateAndCreatedAtAfter(
            User createdBy, String title, LocalDate date, LocalDateTime after);


    // 일정을 쓰는 요청의 첫 조회. 겹친 요청은 앞 요청이 끝난 뒤의 값을 읽는다 (먼저 읽고 나중에 바꾸면 MariaDB가 1020 오류를 낸다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM Schedule e WHERE e.id = :id")
    Optional<Schedule> findByIdForUpdate(@Param("id") Long id);


    @Query("SELECT s FROM Schedule s WHERE YEAR(s.date) = :year AND MONTH(s.date) = :month")
    List<Schedule> findByYearAndMonth(@Param("year") int year, @Param("month") int month);
}