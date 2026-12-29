package com.smash.common.exception;

import org.springframework.dao.ConcurrencyFailureException;

import java.sql.SQLException;
import java.util.Map;

/** DB 오류가 "다른 요청과 겹쳐서" 난 것인지 가린다. 오류 문구에는 학번이나 기기 토큰이 들어 있을 수 있어 번호만 쓴다 */
public final class DbConflict {

    /** 조건을 먼저 검사하고 쓰므로, 아래 오류는 검사와 쓰기 사이에 다른 요청이 끼어들었을 때 난다 */
    private static final Map<Integer, String> CODES = Map.of(
            1020, "읽은 뒤 바뀐 행",
            1205, "잠금 대기 시간 초과",
            1213, "교착",
            1062, "중복 키",
            1451, "지우려는 행을 다른 행이 참조",
            1452, "참조하는 행이 없음");

    private DbConflict() {
    }

    public static boolean isConflict(Throwable error) {
        return reasonOf(error) != null;
    }

    /** 겹쳐서 난 오류면 로그에 남길 이유, 아니면 null */
    static String reasonOf(Throwable error) {
        boolean concurrency = false;
        int depth = 0;
        for (Throwable e = error; e != null && depth < 20; e = e.getCause(), depth++) {
            if (e instanceof SQLException sql && CODES.containsKey(sql.getErrorCode())) {
                return sql.getErrorCode() + " " + CODES.get(sql.getErrorCode());
            }
            concurrency |= e instanceof ConcurrencyFailureException;
        }
        return concurrency ? "겹친 수정" : null;
    }
}
