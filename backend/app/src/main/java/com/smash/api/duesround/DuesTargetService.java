package com.smash.api.duesround;

import com.smash.domain.duesround.DuesLevel;
import com.smash.domain.duesround.DuesRoundAmount;
import com.smash.domain.duesround.DuesRoundAmountRepository;
import com.smash.domain.duesround.DuesRoundPayment;
import com.smash.domain.duesround.DuesRoundPaymentRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * 회차의 대상 부원: ACTIVE이고 삭제되지 않았고 조가 있으며, 그 조의 요일에 해당하는 금액 행이 회차에 있는 부원.
 * 금액은 현재 소속 조 기준이다 (조 이동 이력은 없다).
 * 부원 수와 상관없이 쿼리 5번(금액, 조, 활동 중 부원, 상태 + 호출하는 쪽의 회차 조회)으로 끝난다.
 */
@Service
@RequiredArgsConstructor
public class DuesTargetService {

    private final DuesRoundAmountRepository amountRepository;
    private final DuesRoundPaymentRepository paymentRepository;
    private final GroupRepository groupRepository;
    private final UserRepository userRepository;

    public record Target(User user, Group group, DuesRoundAmount amount, DuesLevel level, LocalDateTime revertedAt) {
        public boolean unpaid() {
            return level == DuesLevel.NONE;
        }
    }

    public record Targets(List<DuesRoundAmount> amounts, List<Group> groups, List<Target> members) {
    }

    @Transactional(readOnly = true)
    public Targets resolve(Long roundId) {
        List<DuesRoundAmount> amounts = amountRepository.findByRoundId(roundId);
        Map<DayOfWeek, DuesRoundAmount> amountByDay = new HashMap<>();
        for (DuesRoundAmount a : amounts) {
            amountByDay.put(a.getDayOfWeek(), a);
        }

        // 금액 행이 있는 요일의 조만 (조 순서: 요일, 시간대)
        List<Group> groups = groupRepository.findAllOrderByDayOfWeek().stream()
                .filter(g -> amountByDay.containsKey(g.getDayOfWeek()))
                .toList();
        Map<Long, Group> groupById = new HashMap<>();
        for (Group g : groups) {
            groupById.put(g.getId(), g);
        }

        Map<Long, DuesRoundPayment> paymentByUser = new HashMap<>();
        for (DuesRoundPayment p : paymentRepository.findByRoundId(roundId)) {
            paymentByUser.put(p.getUserId(), p);
        }

        List<Target> members = userRepository.findAllActiveMembers().stream()
                .filter(u -> u.getGroupId() != null && groupById.containsKey(u.getGroupId()))
                .sorted(Comparator.comparing(User::getName).thenComparing(User::getId))
                .map(u -> {
                    Group g = groupById.get(u.getGroupId());
                    DuesRoundPayment p = paymentByUser.get(u.getId());
                    return new Target(u, g, amountByDay.get(g.getDayOfWeek()),
                            p == null ? DuesLevel.NONE : p.getLevel(),
                            p == null ? null : p.getRevertedAt());
                })
                .toList();

        return new Targets(amounts, groups, members);
    }
}
