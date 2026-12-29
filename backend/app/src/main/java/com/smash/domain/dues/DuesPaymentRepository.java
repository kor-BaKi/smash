package com.smash.domain.dues;

import com.smash.domain.user.User;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;

import java.util.Optional;

public interface DuesPaymentRepository extends JpaRepository<DuesPayment, Long> {

    // 전체 초기화. 한 문장으로 지우고 지운 수를 돌려준다
    @Modifying
    @Query("DELETE FROM DuesPayment p")
    int deleteEvery();

    Optional<DuesPayment> findByUser(User user);

    boolean existsByUser(User user);

    void deleteByUser(User user);
}
