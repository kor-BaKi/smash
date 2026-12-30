// ApplicationRepository.java
package com.smash.domain.application;

import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

public interface ApplicationRepository extends JpaRepository<Application, Long> {

    // 지금 상태만 읽는다
    @Query("SELECT a.status FROM Application a WHERE a.id = :id")
    Optional<ApplicationStatus> findStatusNow(@Param("id") Long id);

    // 보관 기간이 지났고 같은 학번의 계정이 없는 지원서. 탈퇴로 익명이 된 지원서는 뺀다
    @Query("SELECT a.id FROM Application a WHERE a.createdAt < :before " +
            "AND a.studentNo NOT LIKE CONCAT('" + Application.ANONYMIZED_STUDENT_NO_PREFIX + "', '%') " +
            "AND NOT EXISTS (SELECT 1 FROM User u WHERE u.studentNo = a.studentNo) ORDER BY a.id")
    List<Long> findExpiredWithoutAccount(@Param("before") LocalDateTime before);


    // 지원서를 쓰는 요청의 첫 조회. 겹친 요청은 앞 요청이 끝난 뒤의 값을 읽는다 (먼저 읽고 나중에 바꾸면 MariaDB가 1020 오류를 낸다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM Application e WHERE e.id = :id")
    Optional<Application> findByIdForUpdate(@Param("id") Long id);

    List<Application> findByFormOrderByCreatedAtDesc(ApplicationForm form);
    boolean existsByFormAndStudentNo(ApplicationForm form, String studentNo); // 중복 지원 방지 (같음 폼에 같은 학번)

    List<Application> findByStudentNo(String studentNo);

    // 전체 합격용: 처리 대기 지원서를 잠그고 읽는다. 전체 합격이 동시에 두 번 실행돼도 나중 요청은 먼저 끝날 때까지 기다렸다가
    // 이미 바뀐 상태를 읽으므로 같은 지원서가 두 번 합격 처리되지 않는다
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT a FROM Application a WHERE a.form = :form AND a.status = :status ORDER BY a.createdAt DESC")
    List<Application> findByFormAndStatusForUpdate(
            @Param("form") ApplicationForm form,
            @Param("status") ApplicationStatus status);
}