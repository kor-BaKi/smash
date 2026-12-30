package com.smash.domain.semester;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;

import java.util.List;
import jakarta.persistence.LockModeType;

public interface SemesterRepository extends JpaRepository<Semester, Long> {

    // 학기를 쓰는 요청의 첫 조회. 겹친 요청이 차례로 검사하게 한다 (줄이 하나도 없으면 한쪽이 교착으로 실패하고 409가 된다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM Semester e ORDER BY e.id")
    List<Semester> findAllForUpdate();


    List<Semester> findAllByOrderByStartDateAsc();
}
