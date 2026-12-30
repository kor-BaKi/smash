package com.smash.domain.application;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;
import com.smash.domain.user.User;

public interface ApplicationMemoRepository extends JpaRepository<ApplicationMemo, Long> {

    boolean existsByApplicationAndAdminAndContentAndCreatedAtAfter(
            Application application, User admin, String content, LocalDateTime after);

    List<ApplicationMemo> findByApplicationOrderByCreatedAtAsc(Application application);

    // 한 문장으로 지운다: 두 번 눌러도 모두 성공한다 (이미 없으면 0건)
    @Modifying
    @Query("DELETE FROM ApplicationMemo m WHERE m.id = :id")
    void deleteById(@Param("id") Long id);
    void deleteByApplication(Application application);

    @Modifying
    @Query("DELETE FROM ApplicationMemo x WHERE x.application.id = :applicationId")
    void deleteAllOfApplication(@Param("applicationId") Long applicationId);
}
