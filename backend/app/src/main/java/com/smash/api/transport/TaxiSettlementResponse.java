package com.smash.api.transport;

import com.smash.domain.user.DistinctNames;
import com.smash.domain.transport.TaxiSettlement;
import com.smash.domain.transport.TaxiSettlementPayment;
import lombok.Builder;
import lombok.Getter;

import java.util.List;

@Getter
@Builder
public class TaxiSettlementResponse {
    private Long id;
    private String payerName;
    private String payerDistinctName; // 같은 이름이 있을 때만 (없으면 null)
    private Long payerUserId; // 앱이 "내가 결제자인가"를 판단하는 데 사용 (이름 비교는 동명이인에 취약)
    private int totalAmount;
    private int amountPerPerson;
    private String accountBank;
    private String accountNumber;
    private List<PaymentStatus> payments;

    @Getter
    @Builder
    public static class PaymentStatus {
        private Long userId;
        private String userName;
        private String distinctName; // 같은 이름이 있을 때만 (없으면 null)
        private Boolean isPaid;
        private String paidAt;

        public static PaymentStatus of(TaxiSettlementPayment payment, DistinctNames names) {
            return PaymentStatus.builder()
                    .userId(payment.getUser().getId())
                    .userName(payment.getUser().getName())
                    .distinctName(names.of(payment.getUser()))
                    .isPaid(payment.getIsPaid())
                    .paidAt(payment.getPaidAt() != null
                            ? payment.getPaidAt().toString().substring(0, 16)
                            : null)
                    .build();
        }
    }

    public static TaxiSettlementResponse of(
            TaxiSettlement settlement,
            List<TaxiSettlementPayment> payments,
            DistinctNames names) {
        return TaxiSettlementResponse.builder()
                .id(settlement.getId())
                .payerName(settlement.getPayer().getName())
                .payerDistinctName(names.of(settlement.getPayer()))
                .payerUserId(settlement.getPayer().getId())
                .totalAmount(settlement.getTotalAmount())
                .amountPerPerson(settlement.getAmountPerPerson())
                .accountBank(settlement.getAccountBank())
                .accountNumber(settlement.getAccountNumber())
                .payments(payments.stream()
                        .map(payment -> PaymentStatus.of(payment, names))
                        .toList())
                .build();
    }
}