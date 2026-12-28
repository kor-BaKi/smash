package com.smash.api.transport;

import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushData;
import com.smash.api.fcm.PushDispatcher;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.transport.TransportMemberRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import java.time.Clock;
import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;

/**
 * 호차 배정 알림. 저장할 때마다 전부 지우고 새로 만들므로, 저장 전과 후를 비교해 호차 번호가 바뀐 부원에게만 보낸다.
 * 오늘 활동이고 취소되지 않았을 때만 보낸다. 전체 초기화(reset)는 이 서비스를 부르지 않으므로 알림이 없다.
 * 다른 부원의 이름은 넣지 않는다.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class TransportPushService {

    static final String TITLE = "호차 배정 안내";

    private final TransportMemberRepository transportMemberRepository;
    private final ActivityRepository activityRepository;
    private final FcmService fcmService;
    private final PushDispatcher dispatcher;
    private final Clock clock;

    /** 지금 저장된 부원별 호차 번호 */
    Map<Long, Integer> riderNumbers(Long activityId) {
        Map<Long, Integer> result = new LinkedHashMap<>();
        for (Object[] row : transportMemberRepository.findRiderNumbers(activityId)) {
            result.putIfAbsent((Long) row[0], (Integer) row[1]);
        }
        return result;
    }

    /** 배정을 저장하는 트랜잭션 안에서 부른다. 커밋된 뒤에 보내고, 롤백되면 보내지 않는다 */
    void notifyChanged(Activity activity, Map<Long, Integer> before, Map<Long, Integer> after) {
        if (activity.isCancelled() || !LocalDate.now(clock).equals(activity.getActivityDate())) {
            return;
        }
        Map<Long, Integer> changed = new LinkedHashMap<>(); // 부원 id → 새 호차 번호 (빠졌으면 null)
        after.forEach((userId, number) -> {
            if (!number.equals(before.get(userId))) {
                changed.put(userId, number);
            }
        });
        before.keySet().stream().filter(userId -> !after.containsKey(userId))
                .forEach(userId -> changed.put(userId, null));
        if (changed.isEmpty()) {
            return;
        }
        Long activityId = activity.getId();
        String label = activity.getGroup().getLabel();
        dispatcher.dispatch("호차 배정 알림 activityId=" + activityId, () -> send(activityId, label, changed));
    }

    private void send(Long activityId, String label, Map<Long, Integer> changed) {
        if (activityRepository.findById(activityId).filter(a -> !a.isCancelled()).isEmpty()) {
            return;
        }
        // 연달아 저장하면 알림이 나란히 나갈 수 있다. 지금 배정과 다른 옛 내용은 보내지 않는다 (뒤 저장의 알림이 맞는 내용을 보낸다)
        Map<Long, Integer> current = riderNumbers(activityId);
        for (Map.Entry<Long, Integer> entry : changed.entrySet()) {
            if (Thread.currentThread().isInterrupted()) {
                log.warn("서버 종료로 호차 배정 알림을 멈춥니다: activityId={}", activityId);
                break;
            }
            Long userId = entry.getKey();
            Integer number = entry.getValue();
            if (!Objects.equals(number, current.get(userId))) {
                continue;
            }
            // 한 명이 실패해도 나머지에게는 계속 보낸다
            try {
                fcmService.sendActivityNotificationToUser(userId, TITLE,
                        number == null
                                ? "오늘 " + label + " 활동의 호차 배정이 바뀌었어요"
                                : "오늘 " + label + " 활동은 " + number + "호차예요",
                        PushData.activity(activityId));
            } catch (Exception e) {
                // 예외 메시지에는 이름이나 기기 토큰이 섞일 수 있어 종류만 남긴다
                log.warn("호차 배정 알림 전송 실패: userId={}, activityId={}, 오류={}",
                        userId, activityId, e.getClass().getSimpleName());
            }
        }
    }
}
