package com.smash.auth;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

import java.time.Clock;
import java.time.Duration;

/**
 * 가입 시도 제한. 실패한 가입(잘못된 가입코드, 없는 학번, 불합격 계정 등)만 센다. 성공한 가입은 세지 않는다.
 *
 * - 학번 기준: 5번 실패하면 10분 잠긴다 (로그인 잠금과 같은 수준. 정상 지원자의 오타 한두 번은 막지 않는다)
 * - IP 기준: 20번 실패하면 10분 잠긴다 (한 와이파이를 여러 학생이 같이 써서 학번 기준보다 넉넉하게 둔다.
 *   가입코드를 무작위로 맞혀 보는 시도는 학번을 바꿔 가며 해도 같은 IP에서 분당 2번 정도로 줄어든다)
 * - 요청자 IP를 믿을 수 없으면(null) IP 기준은 쓰지 않는다 (모든 요청이 같은 프록시 주소로 보이면 한 사람의 실패가 모두를 막기 때문)
 * - 성공한 가입은 그 학번의 실패 횟수만 지우고 IP의 횟수는 지우지 않는다 (자기 계정으로 성공해 가며 IP 제한을 풀지 못하게)
 * - 메모리에만 있어서 서버 재시작 때 초기화되고 서버가 여러 대이면 각자 센다
 */
@Component
public class SignupAttemptService {

    static final int STUDENT_MAX_FAILURES = 5;
    static final int IP_MAX_FAILURES = 20;
    static final Duration LOCK_DURATION = Duration.ofMinutes(10);
    static final Duration FAILURE_WINDOW = Duration.ofMinutes(10);
    private static final int PURGE_THRESHOLD = 10_000;

    private final AttemptCounter byStudent;
    private final AttemptCounter byIp;

    @Autowired
    public SignupAttemptService() {
        this(Clock.systemUTC());
    }

    SignupAttemptService(Clock clock) {
        this.byStudent = new AttemptCounter(STUDENT_MAX_FAILURES, LOCK_DURATION, FAILURE_WINDOW, PURGE_THRESHOLD, clock);
        this.byIp = new AttemptCounter(IP_MAX_FAILURES, LOCK_DURATION, FAILURE_WINDOW, PURGE_THRESHOLD, clock);
    }

    private static String studentKey(String studentNo) {
        return studentNo == null ? "" : studentNo.trim();
    }

    /** 학번 기준이나 IP 기준 중 하나라도 잠겨 있으면 true ([clientIp]가 null이면 학번만 본다) */
    public boolean isLocked(String studentNo, String clientIp) {
        return byStudent.isLocked(studentKey(studentNo))
                || (clientIp != null && byIp.isLocked(clientIp));
    }

    public void recordFailure(String studentNo, String clientIp) {
        byStudent.recordFailure(studentKey(studentNo));
        if (clientIp != null) {
            byIp.recordFailure(clientIp);
        }
    }

    /** 성공한 가입: 그 학번의 실패만 지운다 (IP의 실패는 그대로) */
    public void recordSuccess(String studentNo) {
        byStudent.reset(studentKey(studentNo));
    }
}
