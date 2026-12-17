package com.smash.api.assignment;

import lombok.Builder;
import lombok.Getter;

/** 새 학기 초기화를 실행한 결과 (POST /admin/semester/reset). 옛 앱은 releasedCount만 읽는다 */
@Getter
@Builder
public class SemesterResetResponse {
    private int releasedCount;             // 조 배정이 풀린 사용자 수 (옛 앱이 읽는 필드)
    private long availabilityDeletedCount; // 삭제한 가능 요일 행 수
    private int leaderClearedCount;        // 조장을 비운 조 수
    private int viceLeaderClearedCount;    // 부조장을 비운 조 수
}
