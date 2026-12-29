package com.smash.domain.application;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;

import java.util.List;
import java.util.Optional;
import jakarta.persistence.LockModeType;

public interface ApplicationFormRepository extends JpaRepository<ApplicationForm, Long> {

    // 양식과 질문을 바꾸거나 지원서를 내는 요청의 첫 조회. 겹친 요청이 차례로 검사하게 한다 (줄이 하나도 없으면 한쪽이 교착으로 실패하고 409가 된다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM ApplicationForm e ORDER BY e.createdAt DESC")
    List<ApplicationForm> findAllForUpdate();

    Optional<ApplicationForm> findTopByOrderByCreatedAtDesc(); // 가장 최근 폼 1개 조회 (현재 활성 폼)
}
