package com.smash.domain.activity;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;
import jakarta.persistence.LockModeType;

public interface ActivityPhotoRepository extends JpaRepository<ActivityPhoto, Long> {

    // 사진을 쓰는 요청의 첫 조회. 겹친 요청은 앞 요청이 끝난 뒤의 값을 읽는다 (먼저 읽고 나중에 바꾸면 MariaDB가 1020 오류를 낸다)
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT e FROM ActivityPhoto e WHERE e.id = :id")
    Optional<ActivityPhoto> findByIdForUpdate(@Param("id") Long id);

    List<ActivityPhoto> findByActivityOrderByCreatedAtAsc(Activity activity);
    void deleteByActivity(Activity activity);
}
