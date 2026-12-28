package com.smash.domain.participation;

import org.springframework.data.jpa.repository.EntityGraph;
import com.smash.domain.activity.Activity;
import com.smash.domain.user.User;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface ParticipationRepository extends JpaRepository<Participation, Integer> {

    // 특정 활동에 특정 부원의 응답이 있는지 조회. 재응답(upsert) 처리할 때 사용
    // 있으면 -> 기존 걸 updateType()으로 수정
    // 없으면 -> 새로 Participaiton 생성
    Optional<Participation> findByActivityAndUser(Activity activity, User user);

    // 이 부원이 이월에 쓴 날짜들 (자격이 빠진 날). 활동 id로 쓴 것과 날짜로 쓴 것을 모두 본다.
    // 취소된 활동에 한 이월은 날짜를 쓴 것으로 보지 않는다
    /*
        6/9 활동에서 6/12를 이월했다면 (6/12 활동이 아직 만들어지지 않았어도)
        → Participation { activity=6/9, carryoverTargetDate=6/12, type=CARRYOVER }
        6/12가 되면 내 조 활동의 버튼은 [CARRYOVER, OTHER_GROUP]이고, 6/12는 이월 후보에 다시 나오지 않는다
    */
    @Query("SELECT COALESCE(p.carryoverTargetDate, t.activityDate) FROM Participation p " +
            "LEFT JOIN p.carryoverTarget t " +
            "WHERE p.user.id = :userId AND p.type = 'CARRYOVER' AND p.activity.isCancelled = false " +
            "AND COALESCE(p.carryoverTargetDate, t.activityDate) BETWEEN :start AND :end")
    List<LocalDate> findUsedCarryoverDates(
            @Param("userId") Long userId,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);

    // 그 날짜를 쥐고 있는 이월 (취소된 활동의 이월도 포함). 다시 쓰기 전에 내려놓거나, 복구할 때 이미 쓴 날짜인지 볼 때 쓴다
    @Query("SELECT p FROM Participation p JOIN FETCH p.activity LEFT JOIN FETCH p.carryoverTarget t " +
            "WHERE p.user.id IN :userIds AND p.type = 'CARRYOVER' " +
            "AND COALESCE(p.carryoverTargetDate, t.activityDate) IN :dates")
    List<Participation> findCarryoversHolding(
            @Param("userIds") Collection<Long> userIds,
            @Param("dates") Collection<LocalDate> dates);

    // 그 날짜들에 정규 참여한 기록 [userId, activityDate] (취소된 활동 제외)
    @Query("SELECT p.user.id, p.activity.activityDate FROM Participation p " +
            "WHERE p.user.id IN :userIds AND p.type = 'REGULAR' " +
            "AND p.activity.isCancelled = false AND p.activity.activityDate IN :dates")
    List<Object[]> findRegularDates(
            @Param("userIds") Collection<Long> userIds,
            @Param("dates") Collection<LocalDate> dates);

    // 그 날짜를 이미 이월에 쓴 부원들 (활동 마감 임박 알림에서 뺀다). 취소된 활동에 한 이월은 뺀다
    @Query("SELECT p.user.id FROM Participation p LEFT JOIN p.carryoverTarget t " +
            "WHERE p.type = 'CARRYOVER' AND p.activity.isCancelled = false AND COALESCE(p.carryoverTargetDate, t.activityDate) = :date")
    List<Long> findUserIdsWhoUsedCarryoverDate(@Param("date") LocalDate date);

    // 특정 활동에 REGULAR 참여했는지 (hasRegularAttend 헬퍼)
    // 이 활동에 특정 타입으로 참여했는가?
    /*
        6/5에 REGULAR 참여했다면
        → existsByUserAndActivityAndType(user, 6/5활동, REGULAR) = true
        → 이월 후보에서 제외 (이미 참여한 날은 메울 게 없음)
    */
    boolean existsByUserAndActivityAndType(User user, Activity activity, ParticipationType type);


    // 그 달 REGULAR + CARRYOVER 참여 수 (충족 계산). 복구된 활동에서 되살아나지 않은 이월은 세지 않는다 (findFulfilledDates와 같은 기준)
    // 취소된 활동의 응답은 세지 않는다: 보장 횟수(findRegularActivitiesByGroupAndMonth)가 취소된 활동을 이미 빼므로 같은 기준이어야 한다
    @Query("SELECT COUNT(p) FROM Participation p " +
            "WHERE p.user.id = :userId " +
            "AND p.activity.activityDate BETWEEN :start AND :end " +
            "AND p.activity.isCancelled = false " +
            "AND (p.type <> 'CARRYOVER' OR p.carryoverReleasedDate IS NULL) " +
            "AND p.type IN ('REGULAR', 'CARRYOVER')")
    int countFulfilledByUserAndMonth(
            @Param("userId") Long userId,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);


    // 그 달 타조참 목록 (출석 현황). 취소된 활동의 타조참은 목록에서 뺀다
    @Query("SELECT p FROM Participation p " +
            "WHERE p.user.id = :userId " +
            "AND p.activity.activityDate BETWEEN :start AND :end " +
            "AND p.activity.isCancelled = false " +
            "AND p.type = 'OTHER_GROUP'")
    List<Participation> findOtherGroupByUserAndMonth(
            @Param("userId") Long userId,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);

    // 내 참여 기록 (기간 안, 취소된 활동 제외). 활동, 조, 이월 대상 활동을 한 번에 가져와 N+1이 없다
    @Query("SELECT p FROM Participation p " +
            "JOIN FETCH p.activity a " +
            "JOIN FETCH a.group " +
            "LEFT JOIN FETCH p.carryoverTarget " +
            "WHERE p.user.id = :userId " +
            "AND a.activityDate BETWEEN :start AND :end " +
            "AND a.isCancelled = false " +
            "AND (p.type <> 'CARRYOVER' OR p.carryoverReleasedDate IS NULL)")
    List<Participation> findMineInPeriod(
            @Param("userId") Long userId,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);

    // 부원까지 한 번에 가져온다 (참여자 수만큼 조회하지 않게)
    @EntityGraph(attributePaths = "user")
    List<Participation> findByActivity(Activity activity);

    @Query("SELECT p FROM Participation p WHERE p.activity.id IN :activityIds AND p.user.id = :userId")
    List<Participation> findByActivityIdInAndUserId(
            @Param("activityIds") List<Long> activityIds,
            @Param("userId") Long userId);

    // 응답했는가. 되살아나지 않은 이월은 응답하지 않은 것과 같다
    @Query("SELECT COUNT(p) > 0 FROM Participation p WHERE p.activity = :activity AND p.user = :user " +
            "AND (p.type <> 'CARRYOVER' OR p.carryoverReleasedDate IS NULL)")
    boolean existsByActivityAndUser(@Param("activity") Activity activity, @Param("user") User user);

    // 충족 계산용: 여러 부원의 기간 안 REGULAR와 CARRYOVER 응답 날짜를 한 번에 (취소된 활동 제외). [userId, activityDate]
    @Query("SELECT p.user.id, p.activity.activityDate FROM Participation p " +
            "WHERE p.user.id IN :userIds " +
            "AND p.activity.activityDate BETWEEN :start AND :end " +
            "AND p.activity.isCancelled = false " +
            "AND (p.type <> 'CARRYOVER' OR p.carryoverReleasedDate IS NULL) " +
            "AND p.type IN ('REGULAR', 'CARRYOVER')")
    List<Object[]> findFulfilledDates(
            @Param("userIds") java.util.Collection<Long> userIds,
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);

    // 기간 안 타조참 전체 (활동, 조, 부원을 함께 가져와 N+1이 없다). 취소된 활동 제외
    @Query("SELECT p FROM Participation p " +
            "JOIN FETCH p.activity a JOIN FETCH a.group JOIN FETCH p.user " +
            "WHERE a.activityDate BETWEEN :start AND :end " +
            "AND a.isCancelled = false AND p.type = 'OTHER_GROUP' " +
            "ORDER BY a.activityDate ASC, a.id ASC")
    List<Participation> findAllOtherGroupBetween(
            @Param("start") LocalDate start,
            @Param("end") LocalDate end);
}
