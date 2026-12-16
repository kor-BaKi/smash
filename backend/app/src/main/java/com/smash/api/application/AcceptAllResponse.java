package com.smash.api.application;

import lombok.Builder;
import lombok.Getter;

import java.util.List;

/**
 * 전체 합격 결과 (PATCH /api/v1/admin/applications/accept-all).
 * accepted와 skipped는 예전 응답과 이름과 뜻이 같다 (이전 앱 버전이 그대로 읽는다). 나머지는 추가 필드이다.
 */
@Getter
@Builder
public class AcceptAllResponse {

    /** 합격 처리하고 부원 계정을 만든 지원서 수 */
    private int accepted;

    /** 건너뛴 지원서 수 (상태는 그대로 처리 대기) */
    private int skipped;

    /** 건너뛴 이유가 "이미 부원"(같은 학번의 계정이 이미 있음)인 수 */
    private int skippedAlreadyMember;

    /** 건너뛴 이유가 "탈퇴한 지원자의 익명화된 지원서"인 수 (추가 필드. skipped = skippedAlreadyMember + skippedAnonymized) */
    private int skippedAnonymized;

    /** 건너뛴 지원서 id */
    private List<Long> skippedApplicationIds;
}
