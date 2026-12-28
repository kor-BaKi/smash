package com.smash.api.group;

import com.fasterxml.jackson.annotation.JsonProperty;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import lombok.Builder;
import lombok.Getter;

import java.util.List;

/** 부원용 조 편성표의 조 하나. 부원에게 보이는 응답이라 학번, 전화번호, 다른 부원의 사용자 id를 넣지 않는다 */
@Getter
@Builder
public class GroupRosterResponse {

    private Long groupId;
    private DayOfWeek dayOfWeek;
    private TimeSlot timeSlot;
    private String label;         // 예: "금 1-3시"
    private Leader leader;        // 조장. 다른 조에 속하거나 조가 없어도 준다. 지정하지 않았거나 활동 중이 아니면 null
    private Leader viceLeader;    // 부조장 (기준은 조장과 같다)
    private List<Member> members; // 조장, 부조장, 나머지 이름순

    public enum Position { LEADER, VICE_LEADER, MEMBER }

    /** 조장이나 부조장. 어느 조에 속하는지는 넣지 않는다 */
    @Getter
    @Builder
    public static class Leader {
        private String name;
        private String distinctName; // 같은 이름이 있을 때만 (없으면 null)
        private boolean me;          // 요청한 본인인가

        @JsonProperty("isMe")
        public boolean isMe() { return me; }
    }

    @Getter
    @Builder
    public static class Member {
        private String name;
        private String distinctName; // 같은 이름이 있을 때만 (없으면 null)
        private Position position;
        private boolean me;          // 요청한 본인인가

        @JsonProperty("isMe")
        public boolean isMe() { return me; }
    }
}
