package com.smash.domain.transport;

import com.smash.domain.user.User;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;

import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface TaxiSettlementRepository extends JpaRepository<TaxiSettlement, Long> {
    Optional<TaxiSettlement> findByTransportGroup(TransportGroup transportGroup);
    void deleteByTransportGroup(TransportGroup transportGroup);

    List<TaxiSettlement> findByPayer(User payer);

    /**
     * 주어진 호차들 중 정산이 있는 것 (재배정과 초기화 보호용). 공유 잠금 읽기라서, 다른 요청이 방금 끝낸 정산 등록도 놓치지 않는다.
     * [groups]가 비어 있으면 부르지 않는다.
     */
    @Lock(LockModeType.PESSIMISTIC_READ)
    List<TaxiSettlement> findByTransportGroupIn(Collection<TransportGroup> groups);
}
