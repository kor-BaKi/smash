package com.smash.api.transport;

import com.smash.domain.user.DistinctNames;
import com.smash.domain.transport.TransportGroup;
import com.smash.domain.transport.TransportMember;
import lombok.Builder;
import lombok.Getter;

import java.util.List;

@Getter
@Builder
public class TransportGroupResponse {
    private Long groupId;
    private int groupNumber;
    private List<MemberInfo> members;

    @Getter
    @Builder
    private static class MemberInfo {
        private Long userId;
        private String name;
        private String distinctName; // 같은 이름이 있을 때만 (없으면 null)
        private String travelType;
    }

    public static TransportGroupResponse of(
            TransportGroup group, List<TransportMember> members, DistinctNames names
    ) {
        return TransportGroupResponse.builder() // 객체를 JSON으로 변환 ㄴ
                .groupId(group.getId())
                .groupNumber(group.getGroupNumber())
                .members(members.stream()
                        .map(m -> MemberInfo.builder()
                                .userId(m.getUser().getId())
                                .name(m.getUser().getName())
                                .distinctName(names.of(m.getUser()))
                                .travelType(m.getUser().getId() != null
                                        ? null : null) // 나중에 채움
                                .build())
                        .toList())
                .build();
    }
}
