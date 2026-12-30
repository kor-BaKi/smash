package com.smash.domain.activity;

import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;

import java.util.List;
import java.util.Optional;
import jakarta.persistence.LockModeType;

public interface ActivityScheduleRepository extends JpaRepository<ActivitySchedule, Long> {

    // 활동 규칙을 저장하는 요청의 첫 조회. 겹친 요청이 차례로 검사하게 한다 (줄이 하나도 없으면 한쪽이 교착으로 실패하고 409가 된다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM ActivitySchedule e ORDER BY e.id")
    List<ActivitySchedule> findAllForUpdate();


    Optional<ActivitySchedule> findByDayOfWeekAndTimeSlot(DayOfWeek dayOfWeek, TimeSlot timeSlot);

    @Query("SELECT a FROM ActivitySchedule a ORDER BY CASE a.dayOfWeek " +
            "WHEN 'MON' THEN 1 WHEN 'TUE' THEN 2 WHEN 'WED' THEN 3 " +
            "WHEN 'THU' THEN 4 WHEN 'FRI' THEN 5 END, a.timeSlot ASC")
    List<ActivitySchedule> findAllOrderByDayOfWeek();
}
