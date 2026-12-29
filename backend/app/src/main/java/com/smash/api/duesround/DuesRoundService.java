package com.smash.api.duesround;

import com.smash.domain.user.DistinctNames;
import com.smash.api.activity.ActivityDayCalculator;
import com.smash.api.activity.ActivityDayPlanner;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.FreePeriod;
import com.smash.domain.duesround.*;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.semester.Semester;
import com.smash.domain.semester.SemesterRepository;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Clock;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.*;
import java.util.stream.Collectors;

import com.smash.api.duesround.DuesRoundResponses.*;

/**
 * 회비 회차 관리 (임원). 날짜는 Clock으로 Asia/Seoul 기준이다.
 * 보장과 이월 계산은 건드리지 않는다.
 */
@Service
public class DuesRoundService {

    static final int DEFAULT_BASE_FEE = 5000;
    static final int DEFAULT_PER_SESSION_FEE = 2000;
    static final int MAX_AMOUNT = 1_000_000;
    static final int MAX_NAME_LENGTH = 30;
    static final int MAX_SPAN_DAYS = 100; // 회차는 보통 한 달 안팎이다. 너무 긴 기간은 계산을 막는다

    private final DuesRoundRepository roundRepository;
    private final DuesRoundAmountRepository amountRepository;
    private final DuesRoundPaymentRepository paymentRepository;
    private final DuesReminderLogRepository reminderLogRepository;
    private final GroupRepository groupRepository;
    private final UserRepository userRepository;
    private final SemesterRepository semesterRepository;
    private final ActivityDayPlanner planner;
    private final DuesTargetService targetService;
    private final DuesPaymentService paymentService;
    private final Clock clock;

    public DuesRoundService(DuesRoundRepository roundRepository, DuesRoundAmountRepository amountRepository,
                            DuesRoundPaymentRepository paymentRepository,
                            DuesReminderLogRepository reminderLogRepository,
                            GroupRepository groupRepository, UserRepository userRepository,
                            SemesterRepository semesterRepository, ActivityDayPlanner planner,
                            DuesTargetService targetService, DuesPaymentService paymentService, Clock clock) {
        this.roundRepository = roundRepository;
        this.amountRepository = amountRepository;
        this.paymentRepository = paymentRepository;
        this.reminderLogRepository = reminderLogRepository;
        this.groupRepository = groupRepository;
        this.userRepository = userRepository;
        this.semesterRepository = semesterRepository;
        this.planner = planner;
        this.targetService = targetService;
        this.paymentService = paymentService;
        this.clock = clock;
    }

    // ---------------------------------------------------------------- 미리보기 (저장하지 않는다)

    @Transactional(readOnly = true)
    public Preview preview(String startText, String endText, String baseFeeText, String perSessionFeeText) {
        LocalDate start = parseDate(startText, "startDate");
        LocalDate end = parseDate(endText, "endDate");
        int baseFee = parseFee(baseFeeText, DEFAULT_BASE_FEE, "baseFee");
        int perSessionFee = parseFee(perSessionFeeText, DEFAULT_PER_SESSION_FEE, "perSessionFee");
        checkPeriod(start, end);

        ActivityDayPlanner.Plan plan = planner.plan(start, end);
        List<Group> allGroups = groupRepository.findAllOrderByDayOfWeek();

        List<PreviewDay> days = new ArrayList<>();
        for (ActivityDayCalculator.DayPlan d : plan.result().days()) {
            days.add(PreviewDay.builder()
                    .dayOfWeek(d.day())
                    .sessionCount(d.sessionCount())
                    .dates(d.dates())
                    .freeDates(d.freeDates())
                    .outOfSemesterDates(d.outOfSemesterDates())
                    .amount(defaultAmount(baseFee, perSessionFee, d.sessionCount()))
                    .groups(allGroups.stream().filter(g -> g.getDayOfWeek() == d.day())
                            .map(g -> GroupRef.builder().groupId(g.getId()).timeSlot(g.getTimeSlot()).build())
                            .toList())
                    .build());
        }

        Optional<DuesRound> previous = roundRepository.findFirstByEndDateBeforeOrderByEndDateDesc(start);
        List<LocalDate> gap = new ArrayList<>();
        previous.ifPresent(p -> {
            for (LocalDate date = p.getEndDate().plusDays(1); date.isBefore(start); date = date.plusDays(1)) {
                if (ActivityDayCalculator.toGroupDay(date) != null) {
                    gap.add(date);
                }
            }
        });

        return Preview.builder()
                .startDate(start).endDate(end).baseFee(baseFee).perSessionFee(perSessionFee)
                .days(days)
                .freePeriods(plan.freePeriods().stream().map(DuesRoundService::freeRef).toList())
                .previousRoundEndDate(previous.map(DuesRound::getEndDate).orElse(null))
                .gapWeekdays(gap)
                .overlappingRounds(roundRepository.findOverlapping(start, end).stream()
                        .map(r -> RoundRef.builder().id(r.getId()).name(r.getName())
                                .startDate(r.getStartDate()).endDate(r.getEndDate()).build())
                        .toList())
                .build();
    }

    // ---------------------------------------------------------------- 저장

    @Transactional
    public Summary create(DuesRoundRequest request) {
        roundRepository.findAllForUpdate(); // 겹치는 기간 검사가 차례로 돌게 한다. 첫 조회여야 한다
        Fields f = validateFields(request);
        LocalDate today = today();

        if (f.end.isBefore(today)) {
            throw invalid("이미 끝난 기간은 등록할 수 없습니다.");
        }
        rejectOverlap(f.start, f.end, null);
        if (f.due.isBefore(today)) {
            throw invalid("납부 기한은 오늘보다 앞일 수 없습니다.");
        }
        LocalDate payStart = request.getPayStartDate() == null ? today : request.getPayStartDate();
        checkNewPayStart(payStart, today);
        checkPayStartNotAfterDue(payStart, f.due);
        rejectOutsideSemester(f.start, f.end);

        ActivityDayCalculator.Result result = planner.plan(f.start, f.end).result();
        if (result.days().isEmpty()) {
            throw invalid("기간 안에 활동 요일이 없습니다.");
        }
        Map<DayOfWeek, Integer> overrides = overridesOf(request, result);

        DuesRound round = roundRepository.save(DuesRound.builder()
                .name(f.name).startDate(f.start).endDate(f.end).dueDate(f.due).payStartDate(payStart)
                .baseFee(f.baseFee).perSessionFee(f.perSessionFee).build());

        List<DuesRoundAmount> rows = new ArrayList<>();
        for (ActivityDayCalculator.DayPlan d : result.days()) {
            int count = d.sessionCount();
            int amount = overrides.getOrDefault(d.day(), defaultAmount(f.baseFee, f.perSessionFee, count));
            checkAmount(amount);
            rows.add(DuesRoundAmount.builder().roundId(round.getId()).dayOfWeek(d.day())
                    .sessionCount(count).amount(amount).build());
        }
        amountRepository.saveAll(rows);
        return summary(round, rows, today);
    }

    /** 수정 결과. startedNow: 이 수정으로 납부 시작일이 오늘이 돼서 지금 걷기 시작했다 (시작 알림을 보낼 때) */
    public record UpdateResult(Summary summary, boolean startedNow) {
    }

    @Transactional
    public UpdateResult update(Long id, DuesRoundRequest request) {
        roundRepository.findAllForUpdate();
        DuesRound round = findRound(id);
        Fields f = validateFields(request);
        LocalDate today = today();
        boolean started = !round.getStartDate().isAfter(today);

        // 이름과 기한은 시작 후에도 고칠 수 있다. 기한은 바뀔 때만 오늘 이후여야 한다
        if (!f.due.equals(round.getDueDate()) && f.due.isBefore(today)) {
            throw invalid("납부 기한은 오늘보다 앞일 수 없습니다.");
        }

        // 납부 시작일: 활동 기간의 시작 여부와는 따로, 납부가 시작되기 전에만 바꿀 수 있다
        boolean wasCollecting = round.collectionStarted(today);
        LocalDate payStart = request.getPayStartDate() == null
                ? round.effectivePayStartDate() : request.getPayStartDate();
        boolean payStartChanged = !payStart.equals(round.effectivePayStartDate());
        if (payStartChanged) {
            if (wasCollecting) {
                throw invalid("납부가 시작된 회차는 납부 시작일을 바꿀 수 없습니다.");
            }
            checkNewPayStart(payStart, today);
        }
        checkPayStartNotAfterDue(payStart, f.due);

        List<DuesRoundAmount> existing = amountRepository.findByRoundId(id);

        if (started) {
            // 시작된 회차: 기간과 단가는 못 바꾼다 (이름, 기한, 요일별 금액만)
            boolean sameBase = request.getBaseFee() == null || request.getBaseFee() == round.getBaseFee();
            boolean sameFee = request.getPerSessionFee() == null || request.getPerSessionFee() == round.getPerSessionFee();
            if (!f.start.equals(round.getStartDate()) || !f.end.equals(round.getEndDate()) || !sameBase || !sameFee) {
                throw invalid("이미 시작된 회차는 기간과 단가를 바꿀 수 없습니다.");
            }
            round.rename(f.name);
            round.changeDueDate(f.due);
            if (payStartChanged) {
                round.changePayStartDate(payStart);
            }
            Map<DayOfWeek, DuesRoundAmount> byDay = existing.stream()
                    .collect(Collectors.toMap(DuesRoundAmount::getDayOfWeek, a -> a));
            for (DuesRoundRequest.AmountItem item : amountItems(request)) {
                DuesRoundAmount row = byDay.get(item.getDayOfWeek());
                if (row == null) {
                    throw invalid("이 회차에 없는 요일입니다.");
                }
                checkAmount(item.getAmount());
                row.changeAmount(item.getAmount());
            }
            return updateResult(round, existing, wasCollecting, today);
        }

        // 시작 전 회차: 기간, 기한, 단가, 금액 모두 수정
        if (f.end.isBefore(today)) {
            throw invalid("이미 끝난 기간은 등록할 수 없습니다.");
        }
        rejectOverlap(f.start, f.end, id);
        rejectOutsideSemester(f.start, f.end);

        boolean periodOrFeeChanged = !f.start.equals(round.getStartDate()) || !f.end.equals(round.getEndDate())
                || f.baseFee != round.getBaseFee() || f.perSessionFee != round.getPerSessionFee();

        ActivityDayCalculator.Result result = planner.plan(f.start, f.end).result();
        if (result.days().isEmpty()) {
            throw invalid("기간 안에 활동 요일이 없습니다.");
        }
        Map<DayOfWeek, Integer> overrides = overridesOf(request, result);

        round.rename(f.name);
        round.changeDueDate(f.due);
        if (payStartChanged) {
            round.changePayStartDate(payStart);
        }
        round.changePeriod(f.start, f.end, f.baseFee, f.perSessionFee);

        Map<DayOfWeek, DuesRoundAmount> byDay = existing.stream()
                .collect(Collectors.toMap(DuesRoundAmount::getDayOfWeek, a -> a));
        List<DuesRoundAmount> result2 = new ArrayList<>();
        Set<DayOfWeek> keep = new HashSet<>();
        for (ActivityDayCalculator.DayPlan d : result.days()) {
            int count = d.sessionCount();
            DuesRoundAmount row = byDay.get(d.day());
            int computed = defaultAmount(f.baseFee, f.perSessionFee, count);
            if (row == null) {
                int amount = overrides.getOrDefault(d.day(), computed);
                checkAmount(amount);
                row = amountRepository.save(DuesRoundAmount.builder().roundId(id).dayOfWeek(d.day())
                        .sessionCount(count).amount(amount).build());
            } else {
                // 기간이나 단가가 안 바뀌었으면 임원이 고친 금액을 그대로 둔다 (횟수만 새로 맞춘다)
                int base = periodOrFeeChanged ? computed : row.getAmount();
                int amount = overrides.getOrDefault(d.day(), base);
                checkAmount(amount);
                row.recount(count, amount);
            }
            keep.add(d.day());
            result2.add(row);
        }
        for (DuesRoundAmount row : existing) {
            if (!keep.contains(row.getDayOfWeek())) {
                amountRepository.delete(row);
            }
        }
        return updateResult(round, result2, wasCollecting, today);
    }

    @Transactional
    public void delete(Long id) {
        roundRepository.findAllForUpdate();
        DuesRound round = findRound(id);
        if (!round.getStartDate().isAfter(today())) {
            throw invalid("이미 시작된 회차는 삭제할 수 없습니다.");
        }
        reminderLogRepository.deleteByRoundId(id);
        paymentRepository.deleteByRoundId(id);
        amountRepository.deleteByRoundId(id);
        roundRepository.delete(round);
    }

    // ---------------------------------------------------------------- 조회

    @Transactional(readOnly = true)
    public List<Summary> list() {
        List<DuesRound> rounds = roundRepository.findAllByOrderByStartDateDescIdDesc();
        Map<Long, List<DuesRoundAmount>> amounts = rounds.isEmpty() ? Map.of()
                : amountRepository.findByRoundIdIn(rounds.stream().map(DuesRound::getId).toList()).stream()
                .collect(Collectors.groupingBy(DuesRoundAmount::getRoundId));
        LocalDate today = today();
        return rounds.stream()
                .map(r -> summary(r, amounts.getOrDefault(r.getId(), List.of()), today))
                .toList();
    }

    @Transactional(readOnly = true)
    public Detail detail(Long id) {
        DuesRound round = findRound(id);
        DuesTargetService.Targets targets = targetService.resolve(id);

        Map<Long, List<DuesTargetService.Target>> byGroup = targets.members().stream()
                .collect(Collectors.groupingBy(t -> t.group().getId()));

        List<GroupStatus> groups = new ArrayList<>();
        long total = 0;
        Map<DayOfWeek, DuesRoundAmount> amountByDay = targets.amounts().stream()
                .collect(Collectors.toMap(DuesRoundAmount::getDayOfWeek, a -> a));
        for (Group g : targets.groups()) {
            List<DuesTargetService.Target> members = byGroup.getOrDefault(g.getId(), List.of());
            int amount = amountByDay.get(g.getDayOfWeek()).getAmount();
            int expected = amount * members.size();
            total += expected;
            groups.add(GroupStatus.builder()
                    .groupId(g.getId()).dayOfWeek(g.getDayOfWeek()).timeSlot(g.getTimeSlot())
                    .memberCount(members.size())
                    .expectedAmount(expected)
                    .checkedCount((int) members.stream().filter(t -> t.level() != DuesLevel.NONE).count())
                    .confirmedCount((int) members.stream().filter(t -> t.level() == DuesLevel.CONFIRMED).count())
                    .build());
        }

        DistinctNames names = DistinctNames.load(userRepository);
        List<MemberStatus> members = targets.members().stream()
                .map(t -> MemberStatus.builder()
                        .userId(t.user().getId()).name(t.user().getName()).distinctName(names.of(t.user())).studentNo(t.user().getStudentNo())
                        .groupId(t.group().getId()).level(t.level()).revertedAt(t.revertedAt()).build())
                .toList();

        return Detail.builder()
                .id(round.getId()).name(round.getName())
                .startDate(round.getStartDate()).endDate(round.getEndDate()).dueDate(round.getDueDate())
                .payStartDate(round.effectivePayStartDate()).collectionStarted(round.collectionStarted(today()))
                .baseFee(round.getBaseFee()).perSessionFee(round.getPerSessionFee())
                .amounts(amountViews(targets.amounts()))
                .groups(groups).totalExpectedAmount(total).members(members)
                .build();
    }

    // ---------------------------------------------------------------- 임원이 부원 상태를 직접 설정

    /** 멱등 설정. 순서: 회차 404 → 부원 404 → ACTIVE 아님 409 → 대상 아님(조 없음, 요일 금액 없음) 404 */
    public PaymentState setPayment(Long roundId, Long userId, boolean checked, Long adminUserId) {
        if (!roundRepository.existsById(roundId)) {
            throw notFound("회차를 찾을 수 없습니다.");
        }
        User user = userRepository.findById(userId)
                .filter(u -> u.getDeletedAt() == null)
                .orElseThrow(() -> notFound("부원을 찾을 수 없습니다."));
        if (user.getStatus() != Status.ACTIVE) {
            throw new BusinessException("MEMBER_NOT_ACTIVE", "활동 중인 부원이 아닙니다.");
        }
        requireTarget(roundId, user);

        DuesLevel level = paymentService.setChecked(roundId, userId, checked, adminUserId);
        DuesRoundPayment p = paymentRepository.findByRoundIdAndUserId(roundId, userId).orElse(null);
        return PaymentState.builder().roundId(roundId).userId(userId).level(level)
                .revertedAt(p == null ? null : p.getRevertedAt()).build();
    }

    /** 그 부원이 이 회차의 대상인지 (조가 있고 그 조의 요일 금액 행이 있는가). 아니면 404 */
    void requireTarget(Long roundId, User user) {
        if (user.getGroupId() == null) {
            throw notFound("회비 대상이 아닙니다.");
        }
        Group group = groupRepository.findById(user.getGroupId()).orElse(null);
        if (group == null || amountRepository.findByRoundId(roundId).stream()
                .noneMatch(a -> a.getDayOfWeek() == group.getDayOfWeek())) {
            throw notFound("회비 대상이 아닙니다.");
        }
    }

    // ---------------------------------------------------------------- 내부

    private record Fields(String name, LocalDate start, LocalDate end, LocalDate due, int baseFee, int perSessionFee) {
    }

    private Fields validateFields(DuesRoundRequest r) {
        String name = r.getName() == null ? "" : r.getName().trim();
        if (name.isEmpty() || name.length() > MAX_NAME_LENGTH) {
            throw invalid("이름은 1자 이상 " + MAX_NAME_LENGTH + "자 이하로 입력해 주세요.");
        }
        int base = r.getBaseFee() == null ? DEFAULT_BASE_FEE : r.getBaseFee();
        int per = r.getPerSessionFee() == null ? DEFAULT_PER_SESSION_FEE : r.getPerSessionFee();
        checkAmount(base);
        checkAmount(per);
        checkPeriod(r.getStartDate(), r.getEndDate());
        return new Fields(name, r.getStartDate(), r.getEndDate(), r.getDueDate(), base, per);
    }

    private static void checkNewPayStart(LocalDate payStart, LocalDate today) {
        if (payStart.isBefore(today)) {
            throw invalid("납부 시작일은 오늘보다 앞일 수 없습니다.");
        }
    }

    private static void checkPayStartNotAfterDue(LocalDate payStart, LocalDate due) {
        if (payStart.isAfter(due)) {
            throw invalid("납부 시작일은 납부 기한보다 늦을 수 없습니다.");
        }
    }

    private void checkPeriod(LocalDate start, LocalDate end) {
        if (end.isBefore(start)) {
            throw invalid("종료일은 시작일보다 빠를 수 없습니다.");
        }
        if (start.plusDays(MAX_SPAN_DAYS).isBefore(end)) {
            throw invalid("기간은 최대 " + MAX_SPAN_DAYS + "일까지 가능합니다.");
        }
    }

    private void rejectOverlap(LocalDate start, LocalDate end, Long selfId) {
        boolean overlaps = roundRepository.findOverlapping(start, end).stream()
                .anyMatch(r -> selfId == null || !selfId.equals(r.getId()));
        if (overlaps) {
            throw new BusinessException("OVERLAPPING_PERIOD", "이미 등록된 회차와 겹칩니다.");
        }
    }

    // 학기가 등록돼 있으면 기간 전체가 한 학기 안이어야 한다 (학기가 하나도 없으면 제한 없음)
    private void rejectOutsideSemester(LocalDate start, LocalDate end) {
        List<Semester> semesters = semesterRepository.findAll();
        if (!semesters.isEmpty() && semesters.stream().noneMatch(s -> s.contains(start) && s.contains(end))) {
            throw invalid("회차 기간은 한 학기 안이어야 합니다.");
        }
    }

    private static List<DuesRoundRequest.AmountItem> amountItems(DuesRoundRequest request) {
        List<DuesRoundRequest.AmountItem> items = request.getAmounts() == null ? List.of() : request.getAmounts();
        Set<DayOfWeek> seen = new HashSet<>();
        for (DuesRoundRequest.AmountItem item : items) {
            if (item == null || item.getDayOfWeek() == null || item.getAmount() == null) {
                throw invalid("요일별 금액을 올바르게 입력해 주세요.");
            }
            if (!seen.add(item.getDayOfWeek())) {
                throw invalid("같은 요일이 두 번 들어 있습니다.");
            }
        }
        return items;
    }

    private static Map<DayOfWeek, Integer> overridesOf(DuesRoundRequest request, ActivityDayCalculator.Result result) {
        Map<DayOfWeek, Integer> map = new EnumMap<>(DayOfWeek.class);
        for (DuesRoundRequest.AmountItem item : amountItems(request)) {
            if (result.of(item.getDayOfWeek()) == null) {
                throw invalid("이 기간에 활동이 없는 요일입니다.");
            }
            checkAmount(item.getAmount());
            map.put(item.getDayOfWeek(), item.getAmount());
        }
        return map;
    }

    static int defaultAmount(int baseFee, int perSessionFee, int sessionCount) {
        return baseFee + perSessionFee * sessionCount;
    }

    private static void checkAmount(int amount) {
        if (amount < 0 || amount > MAX_AMOUNT) {
            throw invalid("금액은 0원 이상 " + MAX_AMOUNT + "원 이하의 정수여야 합니다.");
        }
    }

    private static LocalDate parseDate(String text, String field) {
        if (text == null || text.isBlank()) {
            throw invalid(field + "를 yyyy-MM-dd 형식으로 입력해 주세요.");
        }
        try {
            return LocalDate.parse(text);
        } catch (DateTimeParseException e) {
            throw invalid(field + "를 yyyy-MM-dd 형식으로 입력해 주세요.");
        }
    }

    private static int parseFee(String text, int defaultValue, String field) {
        if (text == null || text.isBlank()) {
            return defaultValue;
        }
        try {
            int value = Integer.parseInt(text.trim());
            checkAmount(value);
            return value;
        } catch (NumberFormatException e) {
            throw invalid(field + "는 정수로 입력해 주세요.");
        }
    }

    private DuesRound findRound(Long id) {
        return roundRepository.findById(id).orElseThrow(() -> notFound("회차를 찾을 수 없습니다."));
    }

    private LocalDate today() {
        return LocalDate.now(clock);
    }

    private static BusinessException invalid(String message) {
        return new BusinessException("INVALID_INPUT", message);
    }

    private static BusinessException notFound(String message) {
        return new BusinessException("RESOURCE_NOT_FOUND", message);
    }

    private static FreePeriodRef freeRef(FreePeriod p) {
        return FreePeriodRef.builder().id(p.getId()).startDate(p.getStartDate()).endDate(p.getEndDate()).build();
    }

    private static List<AmountView> amountViews(List<DuesRoundAmount> rows) {
        return rows.stream()
                .sorted(Comparator.comparing(DuesRoundAmount::getDayOfWeek))
                .map(a -> AmountView.builder().dayOfWeek(a.getDayOfWeek())
                        .sessionCount(a.getSessionCount()).amount(a.getAmount()).build())
                .toList();
    }

    private static UpdateResult updateResult(DuesRound r, List<DuesRoundAmount> rows, boolean wasCollecting,
                                             LocalDate today) {
        return new UpdateResult(summary(r, rows, today), !wasCollecting && r.collectionStarted(today));
    }

    private static Summary summary(DuesRound r, List<DuesRoundAmount> rows, LocalDate today) {
        return Summary.builder()
                .id(r.getId()).name(r.getName())
                .startDate(r.getStartDate()).endDate(r.getEndDate()).dueDate(r.getDueDate())
                .payStartDate(r.effectivePayStartDate()).collectionStarted(r.collectionStarted(today))
                .baseFee(r.getBaseFee()).perSessionFee(r.getPerSessionFee())
                .amounts(amountViews(rows))
                .build();
    }
}
