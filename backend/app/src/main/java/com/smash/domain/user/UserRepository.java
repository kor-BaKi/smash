package com.smash.domain.user;

import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.Collection;
import java.util.List;
import java.util.Optional;

// JpaRepository<User, Long>에서 User : 다룰 엔티티, Long : PK 타입
public interface UserRepository extends JpaRepository<User, Long> {

    // 로그인과 가입의 첫 조회. 같은 계정의 로그인, 가입, 갱신이 차례로 로그인 유지 정보를 바꾼다
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT u FROM User u WHERE u.studentNo = :studentNo")
    Optional<User> findByStudentNoForUpdate(@Param("studentNo") String studentNo);


    Optional<User> findByStudentNo(String studentNo);

    boolean existsByStudentNo(String studentNo);

    // 주어진 학번 중 이미 users에 있는 것만 한 번에 가져온다 (지원서 목록과 전체 합격에서 지원서마다 조회하지 않으려고).
    // 개별 합격의 existsByStudentNo와 같은 기준이다: 상태(승인 대기, 거절, 활성)와 삭제 표시와 무관하게 같은 학번이 있으면 이미 부원이다
    @Query("SELECT u.studentNo FROM User u WHERE u.studentNo IN :studentNos")
    List<String> findExistingStudentNos(@Param("studentNos") Collection<String> studentNos);

    int countByGroupId(Long groupId);

    // 그 조의 활동 중(ACTIVE)이고 삭제되지 않은 부원 (출석 현황). 전체는 findAllActiveMembers와 같은 기준이다
    @Query("SELECT u FROM User u WHERE u.groupId = :groupId AND u.status = 'ACTIVE' AND u.deletedAt IS NULL")
    List<User> findActiveMembersByGroupId(@Param("groupId") Long groupId);

    // 자동 배정 대상이자 "미배정 부원" 목록: 조가 없고, 활동 중(ACTIVE)이고, 삭제되지 않은 사람.
    // 가입 전(PENDING)과 불합격(REJECTED) 계정은 가능 요일을 낼 수 없어 항상 미배정으로 보이므로 제외한다. 임원은 포함한다.
    // 미리보기, 확정의 대상 비교, GET /admin/members/unassigned가 모두 이 조회를 쓴다 (기준이 어긋나지 않게)
    @Query("SELECT u FROM User u WHERE u.groupId IS NULL AND u.status = 'ACTIVE' AND u.deletedAt IS NULL")
    List<User> findUnassignedMembers();

    List<User> findByGroupId(Long groupId);

    // 조가 배정된 모든 계정 (상태와 관계없이). 새 학기 초기화가 비울 대상이고, 초기화 영향 요약이 같은 조회로 센다
    List<User> findByGroupIdIsNotNull();

    @Query("SELECT u FROM User u WHERE u.status = 'ACTIVE' AND u.deletedAt IS NULL")
    List<User> findAllActiveMembers();

    @Query("SELECT u FROM User u WHERE u.status = 'PENDING' AND u.deletedAt IS NULL ORDER BY u.createdAt DESC")
    List<User> findAllPending();

    @Query("SELECT u FROM User u WHERE u.status IN ('PENDING', 'REJECTED') AND u.deletedAt IS NULL ORDER BY u.createdAt DESC")
    List<User> findAllApplicants();
    @Query("SELECT u FROM User u WHERE u.deletedAt IS NULL ORDER BY u.name ASC")
    List<User> findAllMembers();

    // 회비 목록: 활동 중(ACTIVE)이고 삭제되지 않은 계정만 (임원도 활동 중이면 포함). 이름순. 가입 전과 불합격 계정은 낼 회비가 없다
    @Query("SELECT u FROM User u WHERE u.status = 'ACTIVE' AND u.deletedAt IS NULL ORDER BY u.name ASC, u.id ASC")
    List<User> findAllActiveMembersByName();

    // 활동 중인 임원 (개강 알림 대상)
    @Query("SELECT u FROM User u WHERE u.role = 'ADMIN' AND u.status = 'ACTIVE' AND u.deletedAt IS NULL")
    List<User> findActiveAdmins();

    // 활동 중이고 삭제되지 않은 부원의 이름 전부 (같은 이름이 둘 이상인지 셀 때). 부원 수와 상관없이 조회 한 번
    @Query("SELECT u.name FROM User u WHERE u.status = 'ACTIVE' AND u.deletedAt IS NULL")
    List<String> findActiveNames();

    // 구분 이름을 바꿀 때: 활동 중인 부원을 모두 쓰기 잠금으로 읽어, 동시에 바꾸는 요청이 차례로 검사하게 한다.
    // DB 유니크 제약을 쓰지 않은 이유: 어기면 이름과 구분 이름이 DB 오류 로그에 남는다. 트랜잭션의 첫 조회로 불러야 한다
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT u FROM User u WHERE u.status = 'ACTIVE' AND u.deletedAt IS NULL ORDER BY u.id")
    List<User> findAllActiveForUpdate();

    // 한 부원의 이월과 정규 참여를 바꿀 때: 같은 부원의 요청과 활동 복구를 차례로 처리한다. 트랜잭션의 첫 조회로 불러야 한다
    // (잠금을 기다린 뒤의 조회가 앞 요청이 저장한 내용을 보게)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT u FROM User u WHERE u.id = :id")
    Optional<User> findByIdForUpdate(@Param("id") Long id);

    // 취소한 활동을 복구할 때: 모든 부원의 응답을 잠시 멈추고 한꺼번에 되살린다. 트랜잭션의 첫 조회로 불러야 한다
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT u FROM User u ORDER BY u.id")
    List<User> findAllForUpdate();
}
