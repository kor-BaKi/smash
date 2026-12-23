package com.smash.api.duesround;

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
 * - 기록이 없을 때 동시에 들어오면 유니크 제약 위반이 나는데, 예외를 삼키고 다시 올리는 것으로 처리한다 (500이 나지 않는다).
 * - 이 클래스에는 @Transactional이 없다: 위반이 난 INSERT가 영속성 컨텍스트를 망치지 않도록 문장마다 따로 커밋한다.
 */
@Service
@RequiredArgsConstructor
public class DuesPaymentService {

    private final DuesRoundPaymentRepository paymentRepository;
    private final Clock clock;

    /** target 단계로 올린다 (이미 같거나 높으면 그대로). 올린 뒤의 상태를 돌려준다 */
    public DuesRoundPayment raise(Long roundId, Long userId, DuesLevel target, Long actorUserId) {
        for (int attempt = 0; attempt < 3; attempt++) {
            paymentRepository.raise(roundId, userId, target, lowerThan(target),
                    actorUserId, LocalDateTime.now(clock));
            Optional<DuesRoundPayment> found = paymentRepository.findByRoundIdAndUserId(roundId, userId);
            if (found.isPresent()) {
                if (found.get().getLevel().rank() >= target.rank()) {
                    return found.get();
                }
                continue; // UPDATE 직후에 다른 요청이 낮은 단계로 행을 만들었다: 다시 올린다
            }
            DuesRoundPayment created = DuesRoundPayment.builder()
                    .roundId(roundId).userId(userId).level(DuesLevel.NONE).build();
            created.raiseTo(target, actorUserId);
            try {
                return paymentRepository.saveAndFlush(created);
            } catch (DataIntegrityViolationException e) {
                // 동시에 다른 요청이 먼저 만들었다: 처음부터 다시 (이번에는 UPDATE가 올린다)
            }
        }
        return paymentRepository.findByRoundIdAndUserId(roundId, userId).orElseThrow();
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
