// ApplicationAnswerRepository.java
package com.smash.domain.application;
import org.springframework.data.repository.query.Param;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;

public interface ApplicationAnswerRepository extends JpaRepository<ApplicationAnswer, Long> {
    List<ApplicationAnswer> findByApplicationOrderByQuestionOrderIndex(Application application); // 지원서의 답변을 질문 순서대로 조회
    void deleteByApplication(Application application);

    @Modifying
    @Query("DELETE FROM ApplicationAnswer x WHERE x.application.id = :applicationId")
    void deleteAllOfApplication(@Param("applicationId") Long applicationId);
    boolean existsByQuestion(FormQuestion question); // 이 질문에 대한 답변이 하나라도 있는가
}