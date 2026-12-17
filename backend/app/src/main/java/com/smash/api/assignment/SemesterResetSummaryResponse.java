package com.smash.api.assignment;

import lombok.Builder;
import lombok.Getter;

/** 새 학기 초기화를 실행하면 무엇이 얼마나 바뀌는지 (GET /admin/semester/reset/summary, 읽기 전용) */
@Getter
@Builder
public class SemesterResetSummaryResponse {
    private int releasedMemberCount; // 조 배정이 풀리는 사용자 수 (초기화 결과의 releasedCount와 같은 기준)
    private long availabilityCount;  // 삭제되는 가능 요일 행 수 (전체)
    private int leaderCount;         // 조장이 지정되어 있어 비워질 조 수
    private int viceLeaderCount;     // 부조장이 지정되어 있어 비워질 조 수
}
