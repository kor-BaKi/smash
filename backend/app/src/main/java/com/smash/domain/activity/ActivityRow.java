package com.smash.domain.activity;

import java.time.LocalDate;

/** 활동 행의 가벼운 읽기용 모양 (보장 횟수 계산에 필요한 값만) */
public record ActivityRow(Long groupId, LocalDate activityDate, ActivityType activityType, boolean cancelled) {
}
