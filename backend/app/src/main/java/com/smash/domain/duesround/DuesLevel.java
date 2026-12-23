package com.smash.domain.duesround;

/** 회차별 부원 상태. 올라가기만 하고(NONE → OPENED → CONFIRMED), 임원만 NONE으로 되돌린다. 기록이 없으면 NONE과 같다 */
public enum DuesLevel {
    NONE,       // 미납
    OPENED,     // 1차: 토스 링크를 열었거나 계좌를 복사함 (자동)
    CONFIRMED;  // 2차: 부원이 "송금했어요"를 눌렀거나 임원이 직접 체크

    public int rank() {
        return ordinal();
    }
}
