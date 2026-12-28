package com.smash.api.admin;

import com.fasterxml.jackson.annotation.JsonProperty;
import com.smash.domain.user.DistinctNames;
import com.smash.domain.group.Group;
import com.smash.domain.user.MemberNote;
import com.smash.domain.user.User;
import lombok.Builder;
import lombok.Getter;

import java.util.List;

@Getter
@Builder
public class MemberDetailResponse {
    private Long id;
    private String name;
    private String studentNo;
    private String department;
    private String phone;
    private String role;
    private String status;
    private Long groupId;
    private String groupLabel;
    private List<NoteResponse> notes;
    private String distinctName;      // 보여 줄 구분 이름: 같은 이름이 있을 때만 (없으면 null)
    private String savedDistinctName; // 저장된 구분 이름 (같은 이름이 없어도 준다)
    private boolean hasSameName;      // 활동 중인 부원 중 같은 이름이 있는가

    @JsonProperty("hasSameName")
    public boolean isHasSameName() { return hasSameName; }

    @Getter
    @Builder
    public static class NoteResponse {
        private Long id;
        private String content;
        private String createdAt;

        public static NoteResponse of(MemberNote note) {
            return NoteResponse.builder()
                    .id(note.getId())
                    .content(note.getContent())
                    .createdAt(note.getCreatedAt().toString().substring(0, 16))
                    .build();
        }
    }

    public static MemberDetailResponse of(User user, Group group,
                                          List<MemberNote> notes, DistinctNames names) {
        return MemberDetailResponse.builder()
                .id(user.getId())
                .name(user.getName())
                .distinctName(names.of(user))
                .savedDistinctName(user.getDistinctName())
                .hasSameName(names.hasSameName(user))
                .studentNo(user.getStudentNo())
                .department(user.getDepartment())
                .phone(user.getPhone())
                .role(user.getRole().name())
                .status(user.getStatus().name())
                .groupId(user.getGroupId())
                .groupLabel(group != null ? group.getLabel() : null)
                .notes(notes.stream()
                        .map(NoteResponse::of)
                        .toList())
                .build();
    }
}