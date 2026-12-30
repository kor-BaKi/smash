package com.smash.domain.transport;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

public interface TaxiSettlementPaymentRepository extends JpaRepository<TaxiSettlementPayment, Long> {

    // 읽었을 때의 값에서만 바꾼다. 겹친 요청이 먼저 바꿨으면 0건이고, 그 결과가 이 요청이 바꾸려던 값이다
    @Modifying
    @Transactional
    @Query("UPDATE TaxiSettlementPayment p SET p.isPaid = :paid, p.paidAt = :paidAt WHERE p.id = :id AND p.isPaid <> :paid")
    int changePaid(@Param("id") Long id, @Param("paid") boolean paid, @Param("paidAt") LocalDateTime paidAt);

    @EntityGraph(attributePaths = "user") // 동승자 수만큼 조회하지 않게
    List<TaxiSettlementPayment> findBySettlement(TaxiSettlement settlement);
    Optional<TaxiSettlementPayment> findBySettlementAndUser(
            TaxiSettlement settlement, com.smash.domain.user.User user);
    void deleteBySettlement(TaxiSettlement settlement);
}