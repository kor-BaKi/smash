package com.smash.domain.transport;

import com.smash.domain.activity.Activity;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface TransportGroupRepository extends JpaRepository<TransportGroup, Long> {

    /**
     * 활동의 호차를 쓰기 잠금으로 가져온다 (재배정과 초기화용). 요청 안의 첫 쿼리로 부른다:
     * 잠금 읽기로 시작하면 그 뒤의 읽기는 다른 요청이 이미 끝낸 정산 등록도 본다.
     *
     * 같은 호차에 정산을 등록하는 요청({@link #findByIdForUpdate})과 서로 기다리게 해서, 검사와 삭제 사이에 정산이 끼어들지 못하게 한다.
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select g from TransportGroup g where g.activity.id = :activityId order by g.groupNumber")
    List<TransportGroup> findByActivityIdForUpdate(@Param("activityId") Long activityId);

    /** 정산 등록용: 호차를 쓰기 잠금으로 가져온다 (재배정과 초기화가 끝날 때까지 기다린다) */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select g from TransportGroup g where g.id = :id")
    Optional<TransportGroup> findByIdForUpdate(@Param("id") Long id);

    List<TransportGroup> findByActivityOrderByGroupNumber(Activity activity); // 활동의 택시 그룹 목록을 그룹 번호 순으로 조회
    void deleteByActivity(Activity activity); // 활동의 모든 그룹 삭제 (배정 초기화 시 사용)
}


/*
    Activity (오늘 활동)
      └── TransportGroup (1호차)
            └── TransportMember (김동현)
            └── TransportMember (이서연)
            └── TransportMember (박민수)
      └── TransportGroup (2호차)
            └── TransportMember (최유진)
            └── TransportMember (한소희)
 */