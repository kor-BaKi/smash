package com.smash.domain.transport;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.repository.query.Param;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface TransportMemberRepository extends JpaRepository<TransportMember, Long> {
    @EntityGraph(attributePaths = "user") // 탑승자 수만큼 조회하지 않게
    List<TransportMember> findByTransportGroup(TransportGroup transportGroup); // 특정 그룹의 탑승자 목록 조회
    void deleteByTransportGroup(TransportGroup transportGroup); // 특정 그룹의 탑승자 전체 삭제
    boolean existsByTransportGroupAndUserId(TransportGroup transportGroup, Long userId);

    // 활동의 탑승자와 호차 번호를 한 번에. [userId, groupNumber] (저장 전과 후, 알림을 보낼 때의 비교용)
    @Query("SELECT m.user.id, g.groupNumber FROM TransportMember m JOIN m.transportGroup g " +
            "WHERE g.activity.id = :activityId ORDER BY g.groupNumber, m.id")
    List<Object[]> findRiderNumbers(@Param("activityId") Long activityId);

}