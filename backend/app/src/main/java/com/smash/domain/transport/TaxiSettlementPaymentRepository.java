package com.smash.domain.transport;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
import java.util.Optional;

public interface TaxiSettlementPaymentRepository extends JpaRepository<TaxiSettlementPayment, Long> {
    @EntityGraph(attributePaths = "user") // 동승자 수만큼 조회하지 않게
    List<TaxiSettlementPayment> findBySettlement(TaxiSettlement settlement);
    Optional<TaxiSettlementPayment> findBySettlementAndUser(
            TaxiSettlement settlement, com.smash.domain.user.User user);
    void deleteBySettlement(TaxiSettlement settlement);
}