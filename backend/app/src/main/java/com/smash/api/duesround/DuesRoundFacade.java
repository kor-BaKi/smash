package com.smash.api.duesround;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import java.time.Clock;
import java.time.LocalDate;

/**
 * 회차를 저장한 뒤, 오늘 납부가 시작됐으면 시작 푸시를 보낸다 (시작일이 미래면 매일 09시 작업이 보낸다).
 * @Transactional이 없다: DuesRoundService의 create와 update가 반환될 때 이미 커밋돼 있고,
 * 발송은 다른 스레드가 하므로 응답은 기다리지 않는다. 기록을 남기다 실패해도 로그만 남기므로 저장도 응답도 그대로다.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class DuesRoundFacade {

    private final DuesRoundService roundService;
    private final DuesPushService pushService;
    private final Clock clock;

    public DuesRoundResponses.Summary create(DuesRoundRequest request) {
        DuesRoundResponses.Summary saved = roundService.create(request); // 여기서 커밋된다
        if (saved.isCollectionStarted()) {
            notifyStarted(saved.getId());
        }
        return saved;
    }

    public DuesRoundResponses.Summary update(Long id, DuesRoundRequest request) {
        DuesRoundService.UpdateResult updated = roundService.update(id, request); // 여기서 커밋된다
        if (updated.startedNow()) {
            notifyStarted(id);
        }
        return updated.summary();
    }

    private void notifyStarted(Long roundId) {
        try {
            pushService.requestRoundStarted(roundId, LocalDate.now(clock));
        } catch (Exception e) {
            log.error("회차 시작 푸시 실패: roundId={}", roundId, e);
        }
    }
}
