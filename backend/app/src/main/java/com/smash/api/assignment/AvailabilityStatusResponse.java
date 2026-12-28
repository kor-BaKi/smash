package com.smash.api.assignment;

import lombok.Builder;
import lombok.Getter;

import java.util.List;

/**
 * 가능 요일 제출 현황 (GET /admin/availability/status).
 * 대상은 자동 배정 미리보기와 같다: 조가 없고, 활동 중(ACTIVE)이고, 삭제되지 않은 계정.
 * 개인정보는 이름과 id만 내려 준다
 */
@Getter
@Builder
public class AvailabilityStatusResponse {

    private int targetCount;       // 대상 전체
    private int submittedCount;    // 가능 요일을 1개 이상 낸 대상
    private int notSubmittedCount; // 아직 내지 않은 대상 (= notSubmitted의 크기)
    private List<NotSubmittedItem> notSubmitted; // 이름 가나다순, 같으면 id 오름차순

    @Getter
    @Builder
    public static class NotSubmittedItem {
        private Long userId;
        private String name;
        private String distinctName; // 같은 이름이 있을 때만 (없으면 null)
    }
}
