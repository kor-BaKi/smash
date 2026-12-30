package com.smash.api.application;

import com.smash.domain.application.Application;
import com.smash.domain.application.ApplicationAnswerRepository;
import com.smash.domain.application.ApplicationMemoRepository;
import com.smash.domain.application.ApplicationRepository;
import com.smash.domain.user.UserRepository;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.Clock;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

/**
 * 계정이 만들어지지 않은 오래된 지원서를 답변, 메모와 함께 지운다 (처리방침의 보관 기간).
 * 계정이 있는 지원서는 탈퇴하거나 삭제할 때 WithdrawalService가 처리한다. 양식과 질문은 남긴다.
 */
@Slf4j
@Service
public class ExpiredApplicationCleaner {

    static final int KEEP_MONTHS = 6;

    private final ApplicationRepository applicationRepository;
    private final ApplicationAnswerRepository answerRepository;
    private final ApplicationMemoRepository memoRepository;
    private final UserRepository userRepository;
    private final TransactionTemplate transaction;
    private final Clock clock;

    public ExpiredApplicationCleaner(ApplicationRepository applicationRepository,
                                     ApplicationAnswerRepository answerRepository,
                                     ApplicationMemoRepository memoRepository,
                                     UserRepository userRepository,
                                     PlatformTransactionManager transactionManager,
                                     Clock clock) {
        this.applicationRepository = applicationRepository;
        this.answerRepository = answerRepository;
        this.memoRepository = memoRepository;
        this.userRepository = userRepository;
        this.transaction = new TransactionTemplate(transactionManager);
        this.clock = clock;
    }

    /** 매일 새벽 4시. 기한이 지난 것을 모두 찾으므로, 서버가 꺼져 있어 놓친 날의 것도 다음 실행이 함께 지운다 */
    @Scheduled(cron = "0 0 4 * * *", zone = "Asia/Seoul")
    public void runDaily() {
        clean(LocalDate.now(clock));
    }

    /** 지운 건수를 돌려준다. 한 건씩 따로 지워서, 하나가 실패해도 나머지는 계속한다. 로그에는 건수만 남긴다 */
    int clean(LocalDate today) {
        int deleted = 0;
        int failed = 0;
        for (Long id : applicationRepository.findExpiredWithoutAccount(keepFrom(today).atStartOfDay())) {
            try {
                if (Boolean.TRUE.equals(transaction.execute(status -> deleteOne(id)))) {
                    deleted++;
                }
            } catch (RuntimeException e) {
                failed++;
            }
        }
        if (failed > 0) {
            log.warn("오래된 지원서 삭제: {}건, 실패 {}건 (다음 실행이 다시 지웁니다)", deleted, failed);
        } else {
            log.info("오래된 지원서 삭제: {}건", deleted);
        }
        return deleted;
    }

    /**
     * 아직 지우지 않는 가장 이른 제출일. 제출일의 6개월 뒤 날짜까지는 남기고 그다음 날부터 지운다.
     * 6개월 뒤에 같은 날이 없으면 그 달의 마지막 날로 센다 (8월 31일 → 2월 28일이나 29일).
     */
    static LocalDate keepFrom(LocalDate today) {
        LocalDate date = today.minusMonths(KEEP_MONTHS);
        while (date.plusMonths(KEEP_MONTHS).isBefore(today)) {
            date = date.plusDays(1);
        }
        return date;
    }

    /** 합격 처리와 같은 지원서 잠금을 쓴다: 합격이 먼저면 계정이 보여 지우지 않고, 삭제가 먼저면 합격이 404가 된다 */
    private boolean deleteOne(Long id) {
        Optional<Application> found = applicationRepository.findByIdForUpdate(id);
        if (found.isEmpty() || found.get().isAnonymized()
                || userRepository.existsByStudentNo(found.get().getStudentNo())) {
            return false;
        }
        answerRepository.deleteAllOfApplication(id);
        memoRepository.deleteAllOfApplication(id);
        applicationRepository.deleteAllByIdInBatch(List.of(id));
        return true;
    }
}
