// ApplicationRepository.java
package com.smash.domain.application;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import java.util.List;

public interface ApplicationRepository extends JpaRepository<Application, Long> {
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