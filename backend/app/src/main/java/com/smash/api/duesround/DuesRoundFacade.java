package com.smash.api.duesround;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

/**
 * 회차 저장 뒤에 시작 푸시를 보낸다. @Transactional이 없다: DuesRoundService.create가 반환될 때 이미 커밋돼 있고,
 * 푸시 실패(예외)는 잡아서 로그만 남기므로 저장도 응답도 그대로다.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class DuesRoundFacade {

    private final DuesRoundService roundService;
    private final DuesPushService pushService;

    public DuesRoundResponses.Summary create(DuesRoundRequest request) {
        DuesRoundResponses.Summary saved = roundService.create(request); // 여기서 커밋된다
        try {
            pushService.notifyRoundStarted(saved.getId());
        } catch (Exception e) {
            log.error("회차 시작 푸시 실패: roundId={}", saved.getId(), e);
        }
        return saved;
    }
}
