package com.smash.domain.activity;

import com.smash.domain.group.Group;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import jakarta.persistence.LockModeType;

public interface ActivityRepository extends JpaRepository<Activity, Long> {

    // 호차 배정의 첫 조회. 공유 잠금이라 활동 응답(활동 행을 외래 키로 함께 잡는다)과 서로 막지 않는다
    @Lock(LockModeType.PESSIMISTIC_READ)
    @Query("SELECT a FROM Activity a WHERE a.id = :id")
    Optional<Activity> findByIdForShare(@Param("id") Long id);


    // 활동을 쓰는 요청의 첫 조회. 겹친 요청은 앞 요청이 끝난 뒤의 값을 읽는다 (먼저 읽고 나중에 바꾸면 MariaDB가 1020 오류를 낸다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM Activity e WHERE e.id = :id")
    Optional<Activity> findByIdForUpdate(@Param("id") Long id);


    Optional<Activity> findByGroupAndActivityDate(Group group, LocalDate date);

    @EntityGraph(attributePaths = {"group"})
    List<Activity> findByActivityDate(LocalDate date);

    @Query("SELECT a FROM Activity a WHERE a.group.id = :groupId " +
            "AND a.activityDate BETWEEN :start AND :end " +
            "AND a.isCancelled = false " +
            "AND a.activityType = 'REGULAR'")
    List<Activity> findRegularActivitiesByGroupAndMonth(
            @Param("groupId") Long groupId,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);

    // 그 달 조의 정규 활동 수 (취소 제외). findRegularActivitiesByGroupAndMonth(...).size()와 같은 값을 엔티티 없이 센다
    @Query("SELECT COUNT(a) FROM Activity a WHERE a.group.id = :groupId " +
            "AND a.activityDate BETWEEN :start AND :end " +
            "AND a.isCancelled = false " +
            "AND a.activityType = 'REGULAR'")
    int countRegularActivitiesByGroupAndMonth(
            @Param("groupId") Long groupId,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);

    @Query("SELECT a FROM Activity a WHERE a.group.id = :groupId " +
            "AND a.activityDate BETWEEN :start AND :end " +
            "AND a.isCancelled = false")
    List<Activity> findActivitiesByGroupAndMonth(
            @Param("groupId") Long groupId,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);

    // 취소된 활동까지 포함 (캘린더 표시용). 취소를 제외하는 위 조회는 이월 후보 계산에 쓰이므로 그대로 둔다.
    @Query("SELECT a FROM Activity a WHERE a.group.id = :groupId " +
            "AND a.activityDate BETWEEN :start AND :end " +
            "ORDER BY a.activityDate ASC")
    List<Activity> findAllActivitiesByGroupAndMonth(
            @Param("groupId") Long groupId,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);

    // 보장 횟수 계산용: 여러 조의 기간 안 활동 행을 한 번에 (취소 포함, 엔티티 없이 값만)
    @Query("SELECT new com.smash.domain.activity.ActivityRow(a.group.id, a.activityDate, a.activityType, a.isCancelled) " +
            "FROM Activity a WHERE a.group.id IN :groupIds AND a.activityDate BETWEEN :start AND :end")
    List<ActivityRow> findRowsByGroupIdsBetween(
            @Param("groupIds") Collection<Long> groupIds,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);
}
