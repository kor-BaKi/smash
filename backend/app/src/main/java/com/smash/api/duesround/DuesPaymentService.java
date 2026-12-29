package com.smash.api.duesround;

import com.smash.common.exception.DbConflict;
import com.smash.domain.duesround.DuesLevel;
import com.smash.domain.duesround.DuesRoundPayment;
import com.smash.domain.duesround.DuesRoundPaymentRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;

import java.time.Clock;
import java.time.LocalDateTime;
import java.util.EnumSet;
import java.util.Optional;

/**
 * 회차별 부원 상태 변경. 부원과 임원이 함께 쓴다.
 *
 * - 단계는 올라가기만 한다 (한 문장 UPDATE로 처리: 동시 요청이 높은 단계를 덮어쓰지 못한다).
 * - 기록이 없을 때 동시에 들어오면 유니크 제약 위반이나 교착이 나는데, 예외를 삼키고 다시 올린다.
 *   다시 해도 되는 이유: 몇 번을 올려도 결과가 같고, 문장마다 따로 커밋하며, 알림을 보내지 않는다.
 * - 이 클래스에는 @Transactional이 없다: 위반이 난 INSERT가 영속성 컨텍스트를 망치지 않도록 문장마다 따로 커밋한다.
 */
@Service
@RequiredArgsConstructor
public class DuesPaymentService {

    private static final int ATTEMPTS = 5;

    private final DuesRoundPaymentRepository paymentRepository;
    private final Clock clock;

    /** target 단계로 올린다 (이미 같거나 높으면 그대로). 올린 뒤의 상태를 돌려준다 */
    public DuesRoundPayment raise(Long roundId, Long userId, DuesLevel target, Long actorUserId) {
        for (int attempt = 1; ; attempt++) {
            try {
                Optional<DuesRoundPayment> raised = tryRaise(roundId, userId, target, actorUserId);
                if (raised.isPresent()) {
                    return raised.get();
                }
            } catch (RuntimeException e) {
                // 동시에 다른 요청이 먼저 만들었거나 교착이 났다: 처음부터 다시 (이번에는 UPDATE가 올린다)
                boolean overlapped = e instanceof DataIntegrityViolationException || DbConflict.isConflict(e);
                if (attempt >= ATTEMPTS || !overlapped) {
                    throw e;
                }
                continue;
            }
            if (attempt >= ATTEMPTS) {
                return paymentRepository.findByRoundIdAndUserId(roundId, userId).orElseThrow();
            }
        }
    }

    /** 한 번 올려 본다. UPDATE 직후에 다른 요청이 낮은 단계로 행을 만들었으면 비어 있다 */
    private Optional<DuesRoundPayment> tryRaise(Long roundId, Long userId, DuesLevel target, Long actorUserId) {
        paymentRepository.raise(roundId, userId, target, lowerThan(target), actorUserId, LocalDateTime.now(clock));
        Optional<DuesRoundPayment> found = paymentRepository.findByRoundIdAndUserId(roundId, userId);
        if (found.isPresent()) {
            return found.filter(p -> p.getLevel().rank() >= target.rank());
        }
        DuesRoundPayment created = DuesRoundPayment.builder()
                .roundId(roundId).userId(userId).level(DuesLevel.NONE).build();
        created.raiseTo(target, actorUserId);
        return Optional.of(paymentRepository.saveAndFlush(created));
    }

    /** 임원 설정 (멱등). checked=true면 CONFIRMED, false면 미납으로 되돌림 (이미 미납이거나 기록이 없으면 그대로) */
    public DuesLevel setChecked(Long roundId, Long userId, boolean checked, Long adminUserId) {
        if (checked) {
            return raise(roundId, userId, DuesLevel.CONFIRMED, adminUserId).getLevel();
        }
        paymentRepository.revert(roundId, userId, adminUserId, LocalDateTime.now(clock));
        return paymentRepository.findByRoundIdAndUserId(roundId, userId)
                .map(DuesRoundPayment::getLevel).orElse(DuesLevel.NONE);
    }

    private static EnumSet<DuesLevel> lowerThan(DuesLevel target) {
        EnumSet<DuesLevel> lower = EnumSet.noneOf(DuesLevel.class);
        for (DuesLevel level : DuesLevel.values()) {
            if (level.rank() < target.rank()) {
                lower.add(level);
            }
        }
        return lower;
    }
}
