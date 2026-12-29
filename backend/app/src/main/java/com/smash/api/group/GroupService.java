package com.smash.api.group;

import com.smash.domain.user.DistinctNames;
import java.util.Comparator;
import java.util.Map;
import java.util.stream.Collectors;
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
        groupRepository.findAllForUpdate();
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

    /**
     * 부원용 조 편성표: 모든 조와 그 조의 활동 중인 부원. 활동 중인 계정만 볼 수 있다.
     * 조와 부원 수와 상관없이 조회 3번(본인, 활동 중인 부원 전체, 조 전체)이다.
     * leader와 viceLeader는 소속과 상관없이 지정된 사람이다. members에는 지금 그 조에 속한 사람만 나온다
     */
    @Transactional(readOnly = true)
    public List<GroupRosterResponse> getRoster(Long userId) {
        User me = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "유저를 찾을 수 없습니다."));
        if (me.getStatus() != Status.ACTIVE || me.getDeletedAt() != null) {
            throw new BusinessException("NOT_ACTIVE", "가입이 완료되지 않은 계정입니다.");
        }

        List<User> active = userRepository.findAllActiveMembersByName(); // 이름순, 같으면 id순
        DistinctNames names = DistinctNames.among(active);
        Map<Long, List<User>> byGroup = active.stream()
                .filter(u -> u.getGroupId() != null)
                .collect(Collectors.groupingBy(User::getGroupId));

        Map<Long, User> activeById = active.stream().collect(Collectors.toMap(User::getId, u -> u));

        return groupRepository.findAllOrderByDayOfWeek().stream()
                .map(group -> GroupRosterResponse.builder()
                        .groupId(group.getId())
                        .dayOfWeek(group.getDayOfWeek())
                        .timeSlot(group.getTimeSlot())
                        .label(group.getLabel())
                        .leader(leader(activeById.get(group.getLeaderUserId()), names, userId))
                        .viceLeader(leader(activeById.get(group.getViceLeaderUserId()), names, userId))
                        .members(byGroup.getOrDefault(group.getId(), List.of()).stream()
                                .map(u -> GroupRosterResponse.Member.builder()
                                        .name(u.getName())
                                        .distinctName(names.of(u))
                                        .position(position(group, u.getId()))
                                        .me(u.getId().equals(userId))
                                        .build())
                                .sorted(Comparator.comparing(GroupRosterResponse.Member::getPosition)) // 안정 정렬: 이름순 유지
                                .toList())
                        .build())
                .toList();
    }

    private static GroupRosterResponse.Leader leader(User user, DistinctNames names, Long myId) {
        return user == null ? null : GroupRosterResponse.Leader.builder()
                .name(user.getName())
                .distinctName(names.of(user))
                .me(user.getId().equals(myId))
                .build();
    }

    private static GroupRosterResponse.Position position(Group group, Long userId) {
        if (userId.equals(group.getLeaderUserId())) {
            return GroupRosterResponse.Position.LEADER;
        }
        return userId.equals(group.getViceLeaderUserId())
                ? GroupRosterResponse.Position.VICE_LEADER : GroupRosterResponse.Position.MEMBER;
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
        Group group = groupRepository.findByIdForUpdate(groupId)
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
        Group group = groupRepository.findByIdForUpdate(groupId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."));

        group.assignLeader(null);
    }

    @Transactional
    public GroupResponse assignViceLeader(Long groupId, Long userId) {
        Group group = groupRepository.findByIdForUpdate(groupId)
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
        Group group = groupRepository.findByIdForUpdate(groupId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."));
        group.assignViceLeader(null);
        int memberCount = userRepository.countByGroupId(group.getId());
        return GroupResponse.of(group, memberCount);
    }
}
