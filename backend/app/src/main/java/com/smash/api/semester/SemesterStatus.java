package com.smash.api.semester;

/** 서버 오늘 기준 학기 상태 */
public enum SemesterStatus {
    UPCOMING, // 시작 전 (오늘 < 시작일)
    ONGOING,  // 진행 중 (시작일 <= 오늘 <= 종강일)
    ENDED     // 끝남 (종강일 < 오늘)
}
