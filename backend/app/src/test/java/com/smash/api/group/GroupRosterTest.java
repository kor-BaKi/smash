package com.smash.api.group;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.smash.api.group.GroupRosterResponse.Member;
import com.smash.api.group.GroupRosterResponse.Position;
import com.smash.common.exception.BusinessException;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import jakarta.persistence.EntityManager;
import jakarta.persistence.EntityManagerFactory;
import org.hibernate.SessionFactory;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;

import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/** 부원용 조 편성표 (진짜 DB) */
@DataJpaTest(properties = "spring.jpa.properties.hibernate.generate_statistics=true")
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import(GroupService.class)
class GroupRosterTest {

    @Autowired GroupService service;
    @Autowired UserRepository users;
    @Autowired EntityManager em;
    @Autowired EntityManagerFactory emf;
    private int seq;
    private Group fri;
    private Group mon;
    private User me;

    @BeforeEach
    void data() {
        fri = group(DayOfWeek.FRI, TimeSlot.SLOT_13_15);
        mon = group(DayOfWeek.MON, TimeSlot.SLOT_15_17);
        me = user("나", fri, Status.ACTIVE);
    }

    private Group group(DayOfWeek day, TimeSlot slot) {
        Group g = Group.builder().dayOfWeek(day).timeSlot(slot).build();
        em.persist(g);
        return g;
    }

    private User user(String name, Group group, Status status) {
        User u = User.builder().studentNo("2026" + (7000 + ++seq)).name(name).password("x").department("비밀학과")
                .phone("010-9999-8888").role(Role.MEMBER).status(status).build();
        u.assignGroup(group == null ? null : group.getId());
        return users.save(u);
    }

    private GroupRosterResponse roster(int index) {
        em.flush();
        em.clear();
        return service.getRoster(me.getId()).get(index);
    }

    @Test
    @DisplayName("조는 요일과 시간대 순, 부원은 조장, 부조장, 나머지 이름순이고 본인 여부가 나온다. 부원이 없는 조도 나온다")
    void order() {
        user("가", fri, Status.ACTIVE);
        fri.assignLeader(user("하", fri, Status.ACTIVE).getId());
        fri.assignViceLeader(user("타", fri, Status.ACTIVE).getId());

        assertThat(roster(0).getLabel()).isEqualTo("월 3-5시");
        assertThat(roster(0).getMembers()).isEmpty();
        GroupRosterResponse friday = roster(1);
        assertThat(friday.getDayOfWeek()).isEqualTo(DayOfWeek.FRI);
        assertThat(friday.getTimeSlot()).isEqualTo(TimeSlot.SLOT_13_15);
        assertThat(friday.getMembers()).extracting(Member::getName).containsExactly("하", "타", "가", "나");
        assertThat(friday.getMembers()).extracting(Member::getPosition)
                .containsExactly(Position.LEADER, Position.VICE_LEADER, Position.MEMBER, Position.MEMBER);
        assertThat(friday.getMembers()).extracting(Member::isMe).containsExactly(false, false, false, true);
    }

    @Test
    @DisplayName("활동 중인 부원만 나온다: 가입 대기, 불합격, 삭제된 계정, 조가 없는 부원은 없다. 다른 조로 옮긴 조장은 옛 조에 없다")
    void onlyActive() {
        user("대기", fri, Status.PENDING);
        user("불합격", fri, Status.REJECTED);
        user("조없음", null, Status.ACTIVE);
        User moved = user("옮김", mon, Status.ACTIVE);
        fri.assignLeader(moved.getId());
        User deleted = user("삭제", fri, Status.ACTIVE);
        em.flush();
        em.createQuery("UPDATE User u SET u.deletedAt = CURRENT_TIMESTAMP WHERE u.id = :id")
                .setParameter("id", deleted.getId()).executeUpdate();

        assertThat(roster(1).getMembers()).extracting(Member::getName).containsExactly("나");
        assertThat(roster(0).getMembers()).singleElement()
                .satisfies(m -> assertThat(m.getPosition()).isEqualTo(Position.MEMBER));
    }

    private JsonNode json(int index) {
        return new ObjectMapper().valueToTree(roster(index));
    }

    @Test
    @DisplayName("조장과 부조장은 다른 조에 속하거나 조가 없어도 나온다. members와 position은 그대로다")
    void leadersOutsideGroup() {
        fri.assignLeader(user("조장", mon, Status.ACTIVE).getId());
        fri.assignViceLeader(user("부조장", null, Status.ACTIVE).getId());

        JsonNode friday = json(1);
        assertThat(friday.path("leader").path("name").asText()).isEqualTo("조장");
        assertThat(friday.path("viceLeader").path("name").asText()).isEqualTo("부조장");
        assertThat(roster(1).getMembers()).extracting(Member::getName).containsExactly("나");
        assertThat(roster(0).getMembers()).singleElement()
                .satisfies(m -> assertThat(m.getPosition()).isEqualTo(Position.MEMBER));
    }

    @Test
    @DisplayName("조원인 조장은 leader와 members에 모두 나온다. 본인 여부는 이름이 아니라 id로 정한다")
    void leaderInsideGroup() {
        me.changeDistinctName("큰");
        User sameName = user("나", mon, Status.ACTIVE);
        sameName.changeDistinctName("작은");
        fri.assignLeader(me.getId());
        fri.assignViceLeader(sameName.getId());

        JsonNode friday = json(1);
        assertThat(friday.path("leader").path("isMe").asBoolean()).isTrue();
        assertThat(friday.path("leader").path("distinctName").asText()).isEqualTo("큰");
        assertThat(friday.path("viceLeader").path("isMe").asBoolean(true)).isFalse();
        assertThat(friday.path("viceLeader").path("distinctName").asText()).isEqualTo("작은");
        assertThat(roster(1).getMembers()).singleElement()
                .satisfies(m -> assertThat(m.getPosition()).isEqualTo(Position.LEADER));
    }

    @Test
    @DisplayName("지정하지 않았거나 활동 중이 아닌 조장과 부조장은 null이다 (필드는 있다)")
    void noLeader() {
        fri.assignLeader(user("대기", fri, Status.PENDING).getId());
        User deleted = user("삭제", fri, Status.ACTIVE);
        fri.assignViceLeader(deleted.getId());
        em.flush();
        em.createQuery("UPDATE User u SET u.deletedAt = CURRENT_TIMESTAMP WHERE u.id = :id")
                .setParameter("id", deleted.getId()).executeUpdate();
        for (int i = 0; i < 2; i++) {
            JsonNode group = json(i);
            assertThat(group.has("leader") && group.get("leader").isNull()).isTrue();
            assertThat(group.has("viceLeader") && group.get("viceLeader").isNull()).isTrue();
        }
    }

    @Test
    @DisplayName("구분 이름은 활동 중인 부원끼리 이름이 겹칠 때만 나온다 (다른 조여도)")
    void distinctName() {
        me.changeDistinctName("큰");
        assertThat(roster(1).getMembers().getFirst().getDistinctName()).isNull();
        user("나", mon, Status.ACTIVE);
        assertThat(roster(1).getMembers().getFirst().getDistinctName()).isEqualTo("큰");
    }

    @Test
    @DisplayName("JSON에는 정해진 필드만 있다: 학번, 전화번호, 학과, 사용자 id가 없다")
    void noPrivateFields() {
        User outsider = user("바깥", mon, Status.ACTIVE);
        fri.assignLeader(outsider.getId());
        fri.assignViceLeader(me.getId());
        JsonNode group = new ObjectMapper().valueToTree(roster(1));
        assertThat(group.fieldNames()).toIterable()
                .containsExactlyInAnyOrder("groupId", "dayOfWeek", "timeSlot", "label", "leader", "viceLeader", "members");
        assertThat(group.get("members").get(0).fieldNames()).toIterable()
                .containsExactlyInAnyOrder("name", "distinctName", "position", "isMe");
        for (String position : List.of("leader", "viceLeader")) {
            assertThat(group.get(position).fieldNames()).toIterable()
                    .containsExactlyInAnyOrder("name", "distinctName", "isMe");
        }
        assertThat(group.toString()).doesNotContain(outsider.getStudentNo(), me.getStudentNo(), "010-9999-8888", "비밀학과");
    }

    @Test
    @DisplayName("활동 중이 아닌 계정은 NOT_ACTIVE, 없는 계정은 RESOURCE_NOT_FOUND")
    void access() {
        User pending = user("대기", null, Status.PENDING);
        User left = user("탈퇴", null, Status.ACTIVE);
        left.withdraw();
        em.flush();
        for (Long id : List.of(pending.getId(), left.getId())) {
            assertThatThrownBy(() -> service.getRoster(id))
                    .isInstanceOf(BusinessException.class).extracting("code").isEqualTo("NOT_ACTIVE");
        }
        assertThatThrownBy(() -> service.getRoster(-1L)).extracting("code").isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("조와 부원이 늘어도 쿼리는 3번이다")
    void queryCount() {
        assertThat(queries()).isEqualTo(3);
        for (DayOfWeek day : List.of(DayOfWeek.TUE, DayOfWeek.WED, DayOfWeek.THU)) {
            Group g = group(day, TimeSlot.SLOT_13_15);
            for (int i = 0; i < 10; i++) {
                user("부원" + i, g, Status.ACTIVE);
            }
            g.assignLeader(user("조장", mon, Status.ACTIVE).getId());
            g.assignViceLeader(user("부조장", null, Status.ACTIVE).getId());
        }
        assertThat(queries()).isEqualTo(3);
    }

    private long queries() {
        em.flush();
        em.clear();
        var stats = emf.unwrap(SessionFactory.class).getStatistics();
        stats.clear();
        service.getRoster(me.getId());
        return stats.getPrepareStatementCount();
    }
}
