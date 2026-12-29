package com.smash.domain.group;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;
import jakarta.persistence.LockModeType;

public interface GroupRepository extends JpaRepository<Group, Long> {

    // 조를 만드는 요청의 첫 조회. 겹친 요청이 차례로 검사하게 한다 (줄이 하나도 없으면 한쪽이 교착으로 실패하고 409가 된다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM Group e ORDER BY e.id")
    List<Group> findAllForUpdate();


    // 조를 쓰는 요청의 첫 조회. 겹친 요청은 앞 요청이 끝난 뒤의 값을 읽는다 (먼저 읽고 나중에 바꾸면 MariaDB가 1020 오류를 낸다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM Group e WHERE e.id = :id")
    Optional<Group> findByIdForUpdate(@Param("id") Long id);


    boolean existsByDayOfWeekAndTimeSlot(DayOfWeek dayOfWeek, TimeSlot timeSlot);

    @Query("SELECT g FROM Group g ORDER BY CASE g.dayOfWeek " +
            "WHEN 'MON' THEN 1 WHEN 'TUE' THEN 2 WHEN 'WED' THEN 3 " +
            "WHEN 'THU' THEN 4 WHEN 'FRI' THEN 5 END, g.timeSlot ASC")
    List<Group> findAllOrderByDayOfWeek();

    Optional<Group> findByDayOfWeekAndTimeSlot(DayOfWeek dayOfWeek, TimeSlot timeSlot);

    List<Group> findByLeaderUserId(Long leaderUserId);
    List<Group> findByViceLeaderUserId(Long viceLeaderUserId);
}
