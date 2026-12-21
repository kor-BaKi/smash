package com.smash.api.assignment;

import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Set;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * 제출 현황의 정렬 규칙과 읽기 전용 약속 (저장소를 목으로 바꿔서, 조회 순서가 정렬 결과를 정하지 않음을 확인한다).
 */
class AvailabilityStatusUnitTest {

    private User user(long id, String name) {
        User u = User.builder().studentNo("s" + id).name(name).password("pw")
                .role(Role.MEMBER).status(Status.ACTIVE).build();
        ReflectionTestUtils.setField(u, "id", id);
        return u;
    }

    @Test
    @DisplayName("같은 이름이면 조회된 순서와 상관없이 id 오름차순으로 나온다")
    void sameNameSortedByIdRegardlessOfQueryOrder() {
        UserRepository users = mock(UserRepository.class);
        MemberAvailabilityRepository availability = mock(MemberAvailabilityRepository.class);
        AssignmentService service = new AssignmentService(users, mock(GroupRepository.class), availability);
        // 조회가 id가 큰 쪽을 먼저 돌려줘도 결과는 id 오름차순이어야 한다
        when(users.findUnassignedMembers()).thenReturn(List.of(user(9, "김서연"), user(3, "김서연"), user(5, "강하준")));
        when(availability.findSubmittedUserIds()).thenReturn(Set.of());

        AvailabilityStatusResponse r = service.getAvailabilityStatus();

        assertThat(r.getNotSubmitted()).extracting(AvailabilityStatusResponse.NotSubmittedItem::getUserId)
                .containsExactly(5L, 3L, 9L);
    }

    @Test
    @DisplayName("제출 현황은 읽기 전용 트랜잭션이고 저장소에 쓰지 않는다")
    void readOnly() throws Exception {
        Transactional tx = AssignmentService.class.getMethod("getAvailabilityStatus").getAnnotation(Transactional.class);
        assertThat(tx).isNotNull();
        assertThat(tx.readOnly()).isTrue();

        UserRepository users = mock(UserRepository.class);
        MemberAvailabilityRepository availability = mock(MemberAvailabilityRepository.class);
        AssignmentService service = new AssignmentService(users, mock(GroupRepository.class), availability);
        when(users.findUnassignedMembers()).thenReturn(List.of(user(1, "가")));
        when(availability.findSubmittedUserIds()).thenReturn(Set.of());
        service.getAvailabilityStatus();
        verify(availability, never()).save(org.mockito.ArgumentMatchers.any());
        verify(availability, never()).saveAll(org.mockito.ArgumentMatchers.any());
        verify(availability, never()).deleteByUser(org.mockito.ArgumentMatchers.any());
        verify(availability, never()).deleteAll();
    }
}
