package com.smash.api.group;

import com.smash.common.exception.BusinessException;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.springframework.transaction.annotation.Transactional;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

import java.util.List;

@Service
@RequiredArgsConstructor
public class GroupService {

    private final GroupRepository groupRepository;
    private final UserRepository userRepository;

    @Transactional
    public void createGroups(GroupRequest request) {
        for (GroupRequest.GroupItem item : request.getGroups()) { // 조 배열을 하나씩 순회하면서 이미 존재하는 조합이면 skip, 없으면 새로 저장. 중복 등록을 막는 로직.
            if (!groupRepository.existsByDayOfWeekAndTimeSlot(
                    item.getDayOfWeek(), item.getTimeSlot()
            )) {
                groupRepository.save(Group.builder()
                        .dayOfWeek(item.getDayOfWeek())
                        .timeSlot(item.getTimeSlot())
                        .build());
            }
        }
    }

    @Transactional(readOnly = true)
    public List<GroupResponse> getGroups() {
        return groupRepository.findAllOrderByDayOfWeek()
                .stream()
                .map(group -> {
                    int memberCount = userRepository.countByGroupId(group.getId());
                    return GroupResponse.of(group, memberCount);
                })
                .toList();
    }

    // 조장/부조장은 활동 중인(ACTIVE) 임원만 맡을 수 있다. 없거나 삭제된 계정은 404, 활동 중이 아니면 409 MEMBER_NOT_ACTIVE,
    // 임원이 아니면 400 INVALID_REQUEST. 조장과 부조장은 같은 사람일 수 없다 (어느 쪽을 먼저 지정하든 막는다)
    private User requireActiveAdmin(Long userId, String position) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."
                ));
        if (user.getDeletedAt() != null) {
            throw new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다.");
        }
        if (user.getStatus() != Status.ACTIVE) {
            throw new BusinessException(
                    "MEMBER_NOT_ACTIVE", "가입이 끝난 부원만 " + position + "으로 지정할 수 있습니다.");
        }
        if (user.getRole() != Role.ADMIN) {
            throw new BusinessException(
                    "INVALID_REQUEST", "임원만 " + position + "으로 지정할 수 있습니다.");
        }
        return user;
    }

    @Transactional
    public void assignLeader(Long groupId, GroupRequest.LeaderRequest request) {
        Group group = groupRepository.findById(groupId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."
                ));
        Long userId = request.getLeaderUserId();
        requireActiveAdmin(userId, "조장");
        // 부조장은 조장이 될 수 없음 (부조장을 먼저 지정한 경우도 막는다)
        if (userId.equals(group.getViceLeaderUserId())) {
            throw new BusinessException(
                    "INVALID_REQUEST", "부조장은 조장으로 지정할 수 없습니다.");
        }
        group.assignLeader(userId);
    }

    @Transactional
    public void removeLeader(Long groupId) {
        Group group = groupRepository.findById(groupId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."));

        group.assignLeader(null);
    }

    @Transactional
    public GroupResponse assignViceLeader(Long groupId, Long userId) {
        Group group = groupRepository.findById(groupId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."));

        // 존재, 삭제, 활동 중, 임원 여부를 조장과 같은 기준으로 확인
        requireActiveAdmin(userId, "부조장");

        // 조장과 부조장은 같은 사람일 수 없음
        if (userId.equals(group.getLeaderUserId())) {
            throw new BusinessException(
                    "INVALID_REQUEST", "조장은 부조장으로 지정할 수 없습니다.");
        }

        group.assignViceLeader(userId);
        int memberCount = userRepository.countByGroupId(group.getId());
        return GroupResponse.of(group, memberCount);
    }

    @Transactional
    public GroupResponse removeViceLeader(Long groupId) {
        Group group = groupRepository.findById(groupId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."));
        group.assignViceLeader(null);
        int memberCount = userRepository.countByGroupId(group.getId());
        return GroupResponse.of(group, memberCount);
    }
}
