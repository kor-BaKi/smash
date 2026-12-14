package com.smash.domain.user;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.Collection;
import java.util.List;
import java.util.Optional;

// JpaRepository<User, Long>에서 User : 다룰 엔티티, Long : PK 타입
public interface UserRepository extends JpaRepository<User, Long> {

    Optional<User> findByStudentNo(String studentNo);

    boolean existsByStudentNo(String studentNo);

    // 주어진 학번 중 이미 users에 있는 것만 한 번에 가져온다 (지원서 목록과 전체 합격에서 지원서마다 조회하지 않으려고).
    // 개별 합격의 existsByStudentNo와 같은 기준이다: 상태(승인 대기, 거절, 활성)와 삭제 표시와 무관하게 같은 학번이 있으면 이미 부원이다
    @Query("SELECT u.studentNo FROM User u WHERE u.studentNo IN :studentNos")
    List<String> findExistingStudentNos(@Param("studentNos") Collection<String> studentNos);

    int countByGroupId(Long groupId);

    @Query("SELECT u FROM User u WHERE u.groupId IS NULL AND (u.status = 'ACTIVE' OR u.status = 'PENDING') AND u.deletedAt IS NULL")
    List<User> findUnassignedMembers();

    List<User> findByGroupId(Long groupId);

    @Query("SELECT u FROM User u WHERE u.status = 'ACTIVE' AND u.deletedAt IS NULL")
    List<User> findAllActiveMembers();

    @Query("SELECT u FROM User u WHERE u.status = 'PENDING' AND u.deletedAt IS NULL ORDER BY u.createdAt DESC")
    List<User> findAllPending();

    @Query("SELECT u FROM User u WHERE u.status IN ('PENDING', 'REJECTED') AND u.deletedAt IS NULL ORDER BY u.createdAt DESC")
    List<User> findAllApplicants();
    @Query("SELECT u FROM User u WHERE u.deletedAt IS NULL ORDER BY u.name ASC")
    List<User> findAllMembers();
}
