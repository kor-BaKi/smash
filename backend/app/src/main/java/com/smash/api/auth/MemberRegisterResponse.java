package com.smash.api.auth;

import com.fasterxml.jackson.annotation.JsonProperty;
import lombok.Builder;
import lombok.Getter;

import java.util.List;

@Getter
@Builder
public class MemberRegisterResponse {

    private Long id;
    private String name;
    private String studentNo;
    private String status;
    private String role;
    private Long groupId;
    private String distinctName;      // 보여 줄 구분 이름: 같은 이름이 있을 때만 (없으면 null)
    private String savedDistinctName; // 저장된 구분 이름 (같은 이름이 없어도 준다)
    private boolean hasSameName;      // 활동 중인 부원 중 같은 이름이 있는가

    @JsonProperty("hasSameName")
    public boolean isHasSameName() { return hasSameName; }

    @Getter
    @Builder
    public static class BulkResponse {
        private List<MemberRegisterResponse> succeeded;
        private List<FailedItem> failed;
        private int totalRequested;
        private int successCount;
    }

    @Getter
    @Builder
    public static class FailedItem {
        private String studentNo;
        private String reason;
    }
}
