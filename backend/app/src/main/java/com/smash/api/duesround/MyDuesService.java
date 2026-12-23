package com.smash.api.duesround;

import com.smash.common.exception.BusinessException;
import com.smash.domain.duesround.*;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

import java.time.Clock;
import java.time.LocalDate;
import java.util.*;
import java.util.stream.Collectors;

import com.smash.api.duesround.MyDuesResponses.*;

/**
 * 내 회비 (부원). 대상: ACTIVE이고 삭제되지 않았고 조가 있으며 그 조의 요일 금액 행이 회차에 있는 부원.
 *
 * - 대상이 아니어도 목록 API(current, history)는 오류 없이 빈 목록을 준다 (조가 아직 없는 부원의 홈이 오류 화면이 되지 않게).
 * - 납부 시작 전 회차는 부원에게 없는 것과 같다: 목록에 나오지 않고, opened와 confirm은 404.
 * - 회차를 가리키는 API(opened, confirm)는 대상이 아니면 404 RESOURCE_NOT_FOUND.
 * - 계좌는 내 조의 것만 내려간다 (다른 조의 group_id로 조회하는 경로가 없다).
 * 이 클래스에는 @Transactional이 없다 (상태 변경의 동시성 처리는 DuesPaymentService).
 */
@Service
@RequiredArgsConstructor
public class MyDuesService {

    static final int CURRENT_LIMIT = 2;
    static final int HISTORY_LIMIT = 24;

    private final UserRepository userRepository;
    private final GroupRepository groupRepository;
    private final DuesRoundRepository roundRepository;
    private final DuesRoundAmountRepository amountRepository;
    private final DuesRoundPaymentRepository paymentRepository;
    private final GroupAccountRepository accountRepository;
    private final DuesPaymentService paymentService;
    private final Clock clock;

    /** 내가 대상인 회차 중 CONFIRMED가 아닌 것, 최신순 최대 2개 */
    public List<Current> current(Long userId) {
        LocalDate today = LocalDate.now(clock);
        Mine mine = loadMine(userId, today);
        if (mine == null) {
            return List.of();
        }
        Account account = accountOf(mine.group);
        MyGroup myGroup = MyGroup.builder().groupId(mine.group.getId())
                .dayOfWeek(mine.group.getDayOfWeek()).timeSlot(mine.group.getTimeSlot()).build();

        List<Current> result = new ArrayList<>();
        for (DuesRound round : mine.rounds) {
            DuesRoundAmount amount = mine.amountByRound.get(round.getId());
            if (amount == null) {
                continue;
            }
            DuesRoundPayment payment = mine.paymentByRound.get(round.getId());
            DuesLevel level = payment == null ? DuesLevel.NONE : payment.getLevel();
            if (level == DuesLevel.CONFIRMED) {
                continue;
            }
            result.add(Current.builder()
                    .roundId(round.getId()).name(round.getName())
                    .startDate(round.getStartDate()).endDate(round.getEndDate()).dueDate(round.getDueDate())
                    .payStartDate(round.effectivePayStartDate())
                    .today(today).overdue(round.getDueDate().isBefore(today))
                    .sessionCount(amount.getSessionCount())
                    .baseFee(round.getBaseFee()).perSessionFee(round.getPerSessionFee())
                    .amount(amount.getAmount()).level(level)
                    .reverted(payment != null && payment.getRevertedAt() != null)
                    .myGroup(myGroup).account(account)
                    .build());
            if (result.size() >= CURRENT_LIMIT) {
                break;
            }
        }
        return result;
    }

    /** 내가 대상인 회차 최신순 최대 24개 */
    public List<HistoryItem> history(Long userId) {
        Mine mine = loadMine(userId, LocalDate.now(clock));
        if (mine == null) {
            return List.of();
        }
        List<HistoryItem> result = new ArrayList<>();
        for (DuesRound round : mine.rounds) {
            DuesRoundAmount amount = mine.amountByRound.get(round.getId());
            if (amount == null) {
                continue;
            }
            DuesRoundPayment payment = mine.paymentByRound.get(round.getId());
            result.add(HistoryItem.builder()
                    .roundId(round.getId()).name(round.getName())
                    .startDate(round.getStartDate()).endDate(round.getEndDate()).dueDate(round.getDueDate())
                    .amount(amount.getAmount()).sessionCount(amount.getSessionCount())
                    .level(payment == null ? DuesLevel.NONE : payment.getLevel())
                    .build());
            if (result.size() >= HISTORY_LIMIT) {
                break;
            }
        }
        return result;
    }

    /** 1차: 토스 링크를 열었거나 계좌를 복사했을 때. NONE이거나 기록이 없을 때만 올린다 (멱등) */
    public LevelResult opened(Long userId, Long roundId) {
        requireTarget(userId, roundId);
        return levelResult(roundId, paymentService.raise(roundId, userId, DuesLevel.OPENED, userId));
    }

    /** 2차: "송금했어요". CONFIRMED로 올린다 (멱등, 내려가지 않는다) */
    public LevelResult confirm(Long userId, Long roundId) {
        requireTarget(userId, roundId);
        return levelResult(roundId, paymentService.raise(roundId, userId, DuesLevel.CONFIRMED, userId));
    }

    // ---------------------------------------------------------------- 내부

    private static LevelResult levelResult(Long roundId, DuesRoundPayment p) {
        return LevelResult.builder().roundId(roundId).level(p.getLevel()).build();
    }

    private record Mine(User user, Group group, List<DuesRound> rounds,
                        Map<Long, DuesRoundAmount> amountByRound,
                        Map<Long, DuesRoundPayment> paymentByRound) {
    }

    /** 내가 회비 대상이 될 수 있는 상태(ACTIVE, 조 있음)면 납부가 시작된 회차들과 내 금액, 내 상태를 한 번에 읽는다. 아니면 null */
    private Mine loadMine(Long userId, LocalDate today) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "유저를 찾을 수 없습니다."));
        if (user.getStatus() != Status.ACTIVE || user.getDeletedAt() != null || user.getGroupId() == null) {
            return null;
        }
        Group group = groupRepository.findById(user.getGroupId()).orElse(null);
        if (group == null) {
            return null;
        }
        Map<Long, DuesRoundAmount> amountByRound = amountRepository.findByDayOfWeek(group.getDayOfWeek()).stream()
                .collect(Collectors.toMap(DuesRoundAmount::getRoundId, a -> a, (a, b) -> a));
        Map<Long, DuesRoundPayment> paymentByRound = paymentRepository.findByUserId(userId).stream()
                .collect(Collectors.toMap(DuesRoundPayment::getRoundId, p -> p, (a, b) -> a));
        List<DuesRound> rounds = roundRepository.findAllByOrderByStartDateDescIdDesc().stream()
                .filter(r -> r.collectionStarted(today))
                .toList();
        return new Mine(user, group, rounds, amountByRound, paymentByRound);
    }

    private void requireTarget(Long userId, Long roundId) {
        Mine mine = loadMine(userId, LocalDate.now(clock));
        if (mine == null || mine.rounds.stream().noneMatch(r -> r.getId().equals(roundId))
                || !mine.amountByRound.containsKey(roundId)) {
            throw new BusinessException("RESOURCE_NOT_FOUND", "회비 대상이 아닙니다.");
        }
    }

    // 내 조의 계좌만 (조 id는 항상 내 소속 조에서 나온다)
    private Account accountOf(Group myGroup) {
        return accountRepository.findByGroupId(myGroup.getId())
                .map(a -> Account.builder().bankName(a.getBankName())
                        .accountNumber(a.getAccountNumber()).accountHolder(a.getAccountHolder()).build())
                .orElse(null);
    }
}
