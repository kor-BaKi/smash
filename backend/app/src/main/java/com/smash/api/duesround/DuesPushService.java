package com.smash.api.duesround;

import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushData;
import com.smash.api.fcm.PushDispatcher;
import com.smash.api.fcm.PushTally;
import com.smash.common.exception.BusinessException;
import com.smash.domain.duesround.*;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.semester.Semester;
import com.smash.domain.semester.SemesterRepository;
import com.smash.domain.user.FcmTokenRepository;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.util.*;
import java.util.function.Function;

/**
 * 회비 푸시. 기존 FcmService를 그대로 쓴다.
 *
 * - 푸시에는 부원 이름을 넣지 않는다.
 * - 토큰이 없는 사용자는 건너뛰고(보낸 인원에 세지 않는다), 한 사람의 실패가 나머지를 막지 않는다.
 * - 회비 푸시는 "정산 알림" 설정(settlementNotification)을 따른다: 꺼 둔 사용자는 FcmService가 보내지 않는다.
 *   개강 알림(임원용)은 "활동 알림" 설정을 따른다.
 * - 시작 알림과 독촉은 미납(기록 없음 또는 NONE)에게만 보낸다. 1차(OPENED)와 2차(CONFIRMED)는 제외한다.
 * - 같은 회차, 종류, 범위, 날짜의 독촉은 한 번만: 발송 전에 dues_reminder_log를 먼저 넣고(유니크 제약), 이미 있으면 보내지 않는다.
 * - 시작 알림은 회차당 한 번이다. 독촉과 같이 기록을 먼저 남기고 보내므로, 보내다 실패해도 다시 보내지 않는다.
 * - 납부 시작 전 회차에는 아무것도 보내지 않고, 시작 알림이 나간 날에는 자동 독촉을 보내지 않는다.
 * - 만들기와 수정 직후의 시작 알림, 수동 독촉은 요청 안에서 기록까지만 남기고 발송은 PushDispatcher에 맡긴다.
 *   매일 09시 작업은 지금 스레드에서 차례대로 보낸다 (시작 알림이 먼저, 그다음 자동 독촉).
 * - 이 클래스에는 @Transactional이 없다: 로그 INSERT는 바로 커밋되고, 푸시 중 실패가 로그를 되돌리지 않는다.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class DuesPushService {

    static final String SCOPE_ALL = "ALL";
    static final int OPENING_ALERT_DAYS = 7;

    private final DuesRoundRepository roundRepository;
    private final DuesReminderLogRepository logRepository;
    private final DuesTargetService targetService;
    private final GroupRepository groupRepository;
    private final UserRepository userRepository;
    private final SemesterRepository semesterRepository;
    private final FcmTokenRepository fcmTokenRepository;
    private final FcmService fcmService;
    private final PushDispatcher dispatcher;

    // ---------------------------------------------------------------- 회차 시작 안내

    /** 자리를 차지한 시작 알림. 같은 스레드에서만 쓴다: 다른 스레드에는 id만 넘긴다 */
    private record StartClaim(Long logId, DuesRound round, DuesTargetService.Targets targets) {
    }

    /**
     * 납부가 시작된 회차의 미납 부원에게 그 부원의 금액과 기한을 알린다. 회차당 한 번만 보낸다.
     * 시작 전이거나 기한이 지났거나 이미 보냈으면 보내지 않는다 (0). 다 보낸 뒤에 돌아온다 (매일 09시 작업이 쓴다)
     */
    public int notifyRoundStarted(Long roundId, LocalDate today) {
        StartClaim claimed = claimRoundStart(roundId, today);
        return claimed == null ? 0 : sendRoundStarted(claimed.logId(), claimed.round(), claimed.targets());
    }

    /** notifyRoundStarted와 같은 규칙이지만 기록만 남기고 바로 돌아온다. 발송은 따로 한다 (만들기와 수정 직후) */
    public void requestRoundStarted(Long roundId, LocalDate today) {
        StartClaim claimed = claimRoundStart(roundId, today);
        if (claimed == null) {
            return;
        }
        Long logId = claimed.logId();
        dispatcher.dispatch("시작 알림 roundId=" + roundId, () -> roundRepository.findById(roundId)
                .ifPresent(round -> sendRoundStarted(logId, round, targetService.resolve(roundId))));
    }

    private StartClaim claimRoundStart(Long roundId, LocalDate today) {
        DuesRound round = roundRepository.findById(roundId).orElse(null);
        if (round == null || !round.collectionStarted(today) || round.getDueDate().isBefore(today)
                || logRepository.existsByRoundIdAndKind(roundId, ReminderKind.START)) {
            return null;
        }
        DuesTargetService.Targets targets = targetService.resolve(roundId);
        DuesReminderLog claimed = claim(roundId, ReminderKind.START, SCOPE_ALL, today);
        return claimed == null ? null // 같은 때에 다른 요청이 먼저 보냈다
                : new StartClaim(claimed.getId(), round, targets);
    }

    private int sendRoundStarted(Long logId, DuesRound round, DuesTargetService.Targets targets) {
        Map<Long, Integer> amountByUser = new HashMap<>();
        for (DuesTargetService.Target t : targets.members()) {
            amountByUser.put(t.user().getId(), t.amount().getAmount());
        }
        int sent = sendDues(unpaidUserIds(targets, null), round.getId(), "회비 안내",
                userId -> String.format("%s 회비는 %,d원이에요. 납부 기한은 %s이에요.",
                        round.getName(), amountByUser.get(userId), monthDay(round.getDueDate())));
        logRepository.updateSentCount(logId, sent);
        return sent;
    }

    /** 납부가 시작됐는데 아직 알리지 않은 회차 전부. 09시에 서버가 꺼져 있었으면 다음 실행이 보낸다 */
    int startNotices(LocalDate today) {
        int total = 0;
        for (DuesRound round : roundRepository.findStartNoticePending(today)) {
            if (round.collectionStarted(today)) {
                total += notifyRoundStarted(round.getId(), today);
            }
        }
        return total;
    }

    // ---------------------------------------------------------------- 수동 독촉

    /**
     * 미납자에게만 보낸다. 같은 회차, 같은 범위(전체 또는 조), 같은 날에는 한 번만 (두 번째는 409 REMINDER_ALREADY_SENT).
     * 납부 시작 전이면 400 INVALID_INPUT이고 기록을 남기지 않는다.
     * 기록을 남기면 바로 돌아오고 발송은 따로 한다.
     *
     * @return 알림 대상 인원: 요청한 때에 미납이고 기기가 등록된 부원 수 (실제로 받은 인원은 아니다)
     */
    public int sendManualReminder(Long roundId, Long groupId, LocalDate today) {
        DuesRound round = roundRepository.findById(roundId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "회차를 찾을 수 없습니다."));
        if (!round.collectionStarted(today)) {
            throw new BusinessException("INVALID_INPUT", "납부가 시작되기 전에는 독촉을 보낼 수 없습니다.");
        }
        DuesTargetService.Targets targets = targetService.resolve(roundId);

        String scope = SCOPE_ALL;
        if (groupId != null) {
            Group group = groupRepository.findById(groupId).orElse(null);
            if (group == null || targets.groups().stream().noneMatch(g -> g.getId().equals(groupId))) {
                throw new BusinessException("RESOURCE_NOT_FOUND", "이 회차에 없는 조입니다.");
            }
            scope = String.valueOf(groupId);
        }

        int targetCount = withToken(unpaidUserIds(targets, groupId)).size();
        DuesReminderLog claimed = claim(roundId, ReminderKind.MANUAL, scope, today);
        if (claimed == null) {
            throw new BusinessException("REMINDER_ALREADY_SENT", "오늘은 이미 같은 범위에 독촉을 보냈습니다.");
        }
        Long logId = claimed.getId();
        dispatcher.dispatch("독촉 roundId=" + roundId + " 범위=" + scope,
                () -> sendManual(logId, roundId, groupId));
        return targetCount;
    }

    /** 미납자를 다시 조회해서 보낸다: 기다리는 사이에 낸 부원에게는 가지 않는다 */
    private void sendManual(Long logId, Long roundId, Long groupId) {
        DuesRound round = roundRepository.findById(roundId).orElse(null);
        if (round == null) {
            return; // 기다리는 사이에 회차가 지워졌다
        }
        int sent = sendDues(unpaidUserIds(targetService.resolve(roundId), groupId), roundId, "회비 납부 안내",
                userId -> String.format("%s 회비를 아직 내지 않았다면 확인해 주세요. 납부 기한은 %s이에요.",
                        round.getName(), monthDay(round.getDueDate())));
        logRepository.updateSentCount(logId, sent);
    }

    // ---------------------------------------------------------------- 매일 오전 9시

    /** 납부 시작 알림, 자동 독촉(기한 3일 전, 당일), 개강 알림. 한 가지가 실패해도 나머지는 계속한다 */
    public void runDaily(LocalDate today) {
        // 시작 알림이 먼저다: 오늘 시작 알림이 나간 회차에는 아래 자동 독촉을 보내지 않는다
        runSafely("납부 시작 알림", () -> startNotices(today));
        runSafely("D-3 독촉", () -> autoReminders(today, ReminderKind.AUTO_D3, today.plusDays(3),
                "회비 납부 안내",
                r -> String.format("%s 회비 납부 기한이 3일 남았어요. (%s까지)", r.getName(), monthDay(r.getDueDate()))));
        runSafely("D-0 독촉", () -> autoReminders(today, ReminderKind.AUTO_D0, today,
                "회비 납부 안내",
                r -> String.format("오늘이 %s 회비 납부 기한이에요.", r.getName())));
        runSafely("개강 알림", () -> notifyUnassignedBeforeOpening(today));
    }

    int autoReminders(LocalDate today, ReminderKind kind, LocalDate dueDate, String title,
                      Function<DuesRound, String> body) {
        int total = 0;
        for (DuesRound round : roundRepository.findByDueDate(dueDate)) {
            if (!round.collectionStarted(today)
                    || logRepository.existsByRoundIdAndKindAndSentDate(round.getId(), ReminderKind.START, today)) {
                continue; // 납부 시작 전이거나, 오늘 시작 알림이 이미 나갔다
            }
            DuesReminderLog claimed = claim(round.getId(), kind, SCOPE_ALL, today);
            if (claimed == null) {
                continue; // 오늘 이미 보냈다
            }
            Set<Long> unpaid = unpaidUserIds(targetService.resolve(round.getId()), null);
            String text = body.apply(round);
            int sent = sendDues(unpaid, round.getId(), title, userId -> text);
            claimed.recordSent(sent);
            logRepository.save(claimed);
            total += sent;
        }
        return total;
    }

    /** 학기 시작일이 오늘+7일인 학기가 있으면, 활동 중인데 조가 없는 부원 수를 임원 전원에게 알린다 (0명이면 안 보낸다) */
    int notifyUnassignedBeforeOpening(LocalDate today) {
        LocalDate target = today.plusDays(OPENING_ALERT_DAYS);
        boolean opening = semesterRepository.findAll().stream()
                .map(Semester::getStartDate).anyMatch(target::equals);
        if (!opening) {
            return 0;
        }
        int unassigned = userRepository.findUnassignedMembers().size();
        if (unassigned < 1) {
            return 0;
        }
        List<Long> adminIds = userRepository.findActiveAdmins().stream().map(User::getId).toList();
        String body = String.format("개강이 7일 남았는데 아직 조에 배정되지 않은 부원이 %d명이에요.", unassigned);
        return PushTally.count("개강 알림", () -> {
            int sent = 0;
            for (Long adminId : withToken(adminIds)) {
                try {
                    fcmService.sendActivityNotificationToUser(adminId, "개강 안내", body, PushData.semester());
                    sent++;
                } catch (Exception e) {
                    // 예외 메시지에는 이름이나 기기 토큰이 섞일 수 있어 종류만 남긴다
                    log.warn("개강 알림 전송 실패: userId={}, 오류={}", adminId, e.getClass().getSimpleName());
                }
            }
            return sent;
        });
    }

    // ---------------------------------------------------------------- 내부

    private Set<Long> unpaidUserIds(DuesTargetService.Targets targets, Long groupId) {
        Set<Long> ids = new LinkedHashSet<>();
        for (DuesTargetService.Target t : targets.members()) {
            if (t.unpaid() && (groupId == null || t.group().getId().equals(groupId))) {
                ids.add(t.user().getId());
            }
        }
        return ids;
    }

    /** 독촉을 보낼 자리를 먼저 차지한다. 이미 있으면(유니크 제약) null */
    private DuesReminderLog claim(Long roundId, ReminderKind kind, String scope, LocalDate date) {
        try {
            return logRepository.saveAndFlush(DuesReminderLog.builder()
                    .roundId(roundId).kind(kind).scopeKey(scope).sentDate(date).build());
        } catch (DataIntegrityViolationException e) {
            return null;
        }
    }

    private List<Long> withToken(Collection<Long> userIds) {
        if (userIds.isEmpty()) {
            return List.of();
        }
        Set<Long> tokened = new HashSet<>(fcmTokenRepository.findUserIdsWithToken(userIds));
        return userIds.stream().filter(tokened::contains).toList();
    }

    /** 토큰이 있는 사용자에게만 보내고, 보낸 인원을 돌려준다 */
    private int sendDues(Collection<Long> userIds, Long roundId, String title, Function<Long, String> body) {
        return PushTally.count(title + " roundId=" + roundId, () -> sendEach(userIds, roundId, title, body));
    }

    private int sendEach(Collection<Long> userIds, Long roundId, String title, Function<Long, String> body) {
        int sent = 0;
        for (Long userId : withToken(userIds)) {
            if (Thread.currentThread().isInterrupted()) {
                log.warn("서버 종료로 회비 푸시를 멈춥니다: roundId={}, 보낸 인원={}", roundId, sent);
                break;
            }
            try {
                fcmService.sendSettlementNotification(userId, title, body.apply(userId), PushData.dues(roundId));
                sent++;
            } catch (Exception e) {
                // 예외 메시지에는 이름이나 기기 토큰이 섞일 수 있어 종류만 남긴다
                log.warn("회비 푸시 전송 실패: userId={}, roundId={}, 오류={}",
                        userId, roundId, e.getClass().getSimpleName());
            }
        }
        return sent;
    }

    private static String monthDay(LocalDate date) {
        return date.getMonthValue() + "월 " + date.getDayOfMonth() + "일";
    }

    private void runSafely(String what, Runnable task) {
        try {
            task.run();
        } catch (Exception e) {
            log.error("{} 처리 중 오류", what, e);
        }
    }
}
