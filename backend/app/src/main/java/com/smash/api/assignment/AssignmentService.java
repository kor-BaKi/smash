package com.smash.api.assignment;

import com.smash.domain.user.DistinctNames;
import com.smash.common.exception.BusinessException;
import com.smash.domain.availability.MemberAvailability;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.*;
import java.util.stream.Collectors;

@Slf4j
@Service
@RequiredArgsConstructor
public class AssignmentService {

    /*
    선택지 적은 부원부터 순서대로
    → 가능 조 중 현재 인원 가장 적은 조 선택
    → 동점이면 id 오름차순 (결정적 결과 보장)
    */

    private final UserRepository userRepository;
    private final GroupRepository groupRepository;
    private final MemberAvailabilityRepository availabilityRepository;

    // 가능 요일 제출
    // 순서: 활동 중인 계정인가 → 이미 조가 있는가 → 조가 모두 있는가 → 저장.
    // 조가 하나라도 없으면 기존 가능 요일을 지우기 전에 거절한다 (일부만 저장되거나 기존 값이 사라지는 일이 없다)
    @Transactional
    public List<AvailabilityResponse> submitAvailability(Long userId, AvailabilityRequest request) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "유저를 찾을 수 없습니다."
                ));

        // 가입이 끝나지 않았거나 탈퇴한 계정은 낼 수 없다 (로그인이 막는 계정과 같은 기준, 이미 받은 토큰으로 오는 요청을 막는다)
        if (user.getStatus() != Status.ACTIVE || user.getDeletedAt() != null) {
            throw new BusinessException("NOT_ACTIVE", "가입이 완료되지 않은 계정입니다.");
        }

        if (user.getGroupId() != null) {
            throw new BusinessException("ALREADY_ASSIGNED", "이미 배정이 완료되어 수정할 수 없습니다.");
        }

        // 같은 조를 여러 번 보내도 한 번만 저장한다 (처음 나온 순서 유지)
        Set<Long> groupIds = new LinkedHashSet<>();
        for (Long groupId : request.getGroupIds()) {
            if (groupId == null) {
                throw new BusinessException("INVALID_REQUEST", "조 번호가 비어 있습니다.");
            }
            groupIds.add(groupId);
        }

        List<Group> groups = new ArrayList<>();
        for (Long groupId : groupIds) {
            groups.add(groupRepository.findById(groupId)
                    .orElseThrow(() -> new BusinessException(
                            "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."
                    )));
        }

        // 기존 가능요일 전체 삭제 후 재저장 (덮어쓰기)
        availabilityRepository.deleteByUser(user);

        List<MemberAvailability> availabilities = new ArrayList<>();
        for (Group group : groups) {
            availabilities.add(MemberAvailability.builder()
                    .user(user)
                    .group(group)
                    .build());
        }

        availabilityRepository.saveAll(availabilities);

        return availabilities.stream()
                .map(a -> AvailabilityResponse.builder()
                        .groupId(a.getGroup().getId())
                        .dayOfWeek(a.getGroup().getDayOfWeek())
                        .timeSlot(a.getGroup().getTimeSlot())
                        .label(a.getGroup().getLabel())
                        .build())
                .toList();
    }

    // 본인 가능 요일 조회
    @Transactional
    public List<AvailabilityResponse> getMyAvailability(Long userId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "유저를 찾을 수 없습니다."
                ));
        
        return availabilityRepository.findByUser(user)
                .stream()
                .map(a -> AvailabilityResponse.builder()
                        .groupId(a.getGroup().getId())
                        .dayOfWeek(a.getGroup().getDayOfWeek())
                        .timeSlot(a.getGroup().getTimeSlot())
                        .label(a.getGroup().getLabel())
                        .build())
                .toList();
    }

    // 가능 요일 제출 현황 (관리자). 읽기 전용, 쿼리는 부원 수와 상관없이 두 번이다:
    // 대상(미리보기와 같은 조회) 한 번, 가능 요일이 있는 사용자 id 집합 한 번.
    @Transactional(readOnly = true)
    public AvailabilityStatusResponse getAvailabilityStatus() {
        List<User> targets = userRepository.findUnassignedMembers();
        Set<Long> submittedIds = availabilityRepository.findSubmittedUserIds();

        DistinctNames names = DistinctNames.load(userRepository);
        List<AvailabilityStatusResponse.NotSubmittedItem> notSubmitted = targets.stream()
                .filter(u -> !submittedIds.contains(u.getId()))
                .sorted(Comparator
                        .comparing(User::getName, Comparator.nullsLast(Comparator.<String>naturalOrder()))
                        .thenComparing(User::getId))
                .map(u -> AvailabilityStatusResponse.NotSubmittedItem.builder()
                        .userId(u.getId())
                        .name(u.getName())
                        .distinctName(names.of(u))
                        .build())
                .toList();

        return AvailabilityStatusResponse.builder()
                .targetCount(targets.size())
                .submittedCount(targets.size() - notSubmitted.size())
                .notSubmittedCount(notSubmitted.size())
                .notSubmitted(notSubmitted)
                .build();
    }

    // 자동 배정
    @Transactional
    public AssignmentPreviewResponse preview() {
        // 1. 미배정 부원 조회
        List<User> unassignedMembers = userRepository.findUnassignedMembers();
        List<Group> allGroups = groupRepository.findAll();

        // 2. 조별 현재 인원 카운터. 이미 조가 있는 활동 중 부원도 센다 (일부만 배정된 상태에서 다시 돌려도 균형이 맞게).
        //    가입 전, 불합격, 삭제된 계정은 세지 않는다. id 순으로 담아서 결과 순서가 항상 같다 (결정적)
        Map<Long, Integer> groupCount = new TreeMap<>(); // Map<조id, 현재인원>
        for (Group group : allGroups) {
            groupCount.put(group.getId(), 0);
        }
        for (User assigned : userRepository.findAllActiveMembers()) {
            if (assigned.getGroupId() != null && groupCount.containsKey(assigned.getGroupId())) {
                groupCount.merge(assigned.getGroupId(), 1, Integer::sum);
            }
        }

        // 3. 부원별 가능 조 목록 구성
        Map<Long, List<Long>> memberAvailableGroups = new HashMap<>(); // Map<부원id, [가능한 조id 목록]>
        for (User member : unassignedMembers) {
            List<Long> groupIds = availabilityRepository.findByUser(member)
                    .stream()
                    .map(a -> a.getGroup().getId())
                    .toList();
            memberAvailableGroups.put(member.getId(), groupIds);
        }

        // 4. 선택지 적은 순으로 정렬 (선택지 개수가 같으면  id 오름차순)
        List<User> sorted = unassignedMembers.stream()
                .sorted(Comparator
                        .comparingInt((User u ) ->
                                memberAvailableGroups.get(u.getId()).size())
                        .thenComparingLong(User::getId))
                .toList();

        // 5. 그리디 배정
        DistinctNames names = DistinctNames.load(userRepository);
        List<AssignmentPreviewResponse.AssignmentItem> assignments = new ArrayList<>();
        List<AssignmentPreviewResponse.UnassignedItem> unassigned = new ArrayList<>();

        for (User member : sorted) {
            List<Long> availableGroupIds = memberAvailableGroups.get(member.getId());

            // 가능 요일 제출하지 않은 부원은 배정 불가 처리하고 continue로 건너뛰기
            if (availableGroupIds.isEmpty()) {
                unassigned.add(AssignmentPreviewResponse.UnassignedItem.builder()
                        .userId(member.getId())
                        .name(member.getName()).distinctName(names.of(member)).reason("NO_AVAILABILITY").build());
                continue;
            }

            // 가능 조 중 인원 가장 적은 조 선택 (동점이면 id 오름차순)
            Long targetGroupId = availableGroupIds.stream()
                    .min(Comparator
                            .comparingInt((Long gId) -> groupCount.get(gId))
                            .thenComparingLong(gId -> gId))
                    .orElseThrow();

            groupCount.put(targetGroupId, groupCount.get(targetGroupId) + 1);

            assignments.add(AssignmentPreviewResponse.AssignmentItem.builder()
                    .userId(member.getId())
                    .name(member.getName()).distinctName(names.of(member))
                    .assignedGroupId(targetGroupId)
                    .availableGroupIds(availableGroupIds)
                    .build());
        }

        // 6. 조별 분포
        Map<Long, Group> groupMap = allGroups.stream()
                .collect(Collectors.toMap(Group::getId, g -> g));

        List<AssignmentPreviewResponse.GroupDistribution> distribution = groupCount.entrySet()
                .stream()
                .map(e -> AssignmentPreviewResponse.GroupDistribution.builder()
                        .groupId(e.getKey())
                        .label(groupMap.get(e.getKey()).getLabel())
                        .count(e.getValue()).build())
                .toList();

        // 7. previewToken 생성. 서버가 보관하지 않으므로 확정 때 검증하지 않는다 (confirm이 대상 집합 비교로 대신한다)
        String previewToken = UUID.randomUUID().toString();
        List<Long> basedOnMemberIds = unassignedMembers.stream()
                .map(User::getId)
                .toList();

        return AssignmentPreviewResponse.builder()
                .previewToken(previewToken)
                .basedOnMemberIds(basedOnMemberIds)
                .assignments(assignments)
                .unassigned(unassigned)
                .groupDistribution(distribution)
                .build();
    }

    // 배정 확정
    // previewToken은 받기만 하고 검증하지 않는다: 서버가 미리보기를 보관하지 않으므로 대조할 값이 없다.
    // 대신 아래의 "현재 미배정 대상 집합 = 미리보기 때의 대상 집합" 비교가 그 역할을 한다.
    // 전체가 한 트랜잭션이다. 어느 검사에서든 걸리면 아무것도 저장하지 않는다
    @Transactional
    public void confirm(AssignmentConfirmRequest request) {
        userRepository.findAllActiveForUpdate(); // 확정이 겹치면 나중 요청은 바뀐 대상을 보고 거절된다. 첫 조회여야 한다
        // 1. 정합성 검증 : 현재 미배정 부원 집합과 대조
        List<Long> currentUnassignedIds = userRepository.findUnassignedMembers()
                .stream()
                .map(User::getId)
                .sorted()
                .toList();
        List<Long> basedOnIds = request.getBasedOnMemberIds()
                .stream()
                .sorted()
                .toList();
        if (!currentUnassignedIds.equals(basedOnIds)) {
            throw new BusinessException("ASSIGNMENT_CONFLICT",
                    "배정 대상이 변경되었습니다. 미리보기를 다시 실행해주세요.");
        }

        // 2. 배정 목록 검증 (저장 전에 전부 확인한다. 하나라도 어기면 전체가 거절된다)
        Set<Long> basedOn = new HashSet<>(request.getBasedOnMemberIds());
        Set<Long> seenUserIds = new HashSet<>();
        for (AssignmentConfirmRequest.AssignmentItem item : request.getAssignments()) {
            if (item.getUserId() == null || item.getGroupId() == null) {
                throw new BusinessException("INVALID_REQUEST", "배정 항목에 부원과 조를 모두 입력해주세요.");
            }
            if (!seenUserIds.add(item.getUserId())) {
                throw new BusinessException("INVALID_REQUEST", "같은 부원이 두 번 배정되었습니다.");
            }
        }
        Map<Long, User> users = new HashMap<>();
        for (AssignmentConfirmRequest.AssignmentItem item : request.getAssignments()) {
            User user = userRepository.findById(item.getUserId())
                    .orElseThrow(() -> new BusinessException(
                            "RESOURCE_NOT_FOUND", "존재하지 않는 유저 입니다."
                    ));
            groupRepository.findById(item.getGroupId())
                    .orElseThrow(() -> new BusinessException(
                            "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."
                    ));
            if (!basedOn.contains(item.getUserId())) {
                throw new BusinessException("INVALID_REQUEST", "미리보기 대상이 아닌 부원이 포함되어 있습니다.");
            }
            boolean available = availabilityRepository.findByUser(user).stream()
                    .anyMatch(a -> a.getGroup().getId().equals(item.getGroupId()));
            if (!available) {
                throw new BusinessException("INVALID_REQUEST", "부원이 가능하다고 낸 조가 아닙니다.");
            }
            users.put(item.getUserId(), user);
        }

        // 3. 저장. 이미 배정된 부원은 건너뜀 (위의 대상 집합 비교를 통과했다면 동시 실행 때만 일어난다)
        for (AssignmentConfirmRequest.AssignmentItem item : request.getAssignments()) {
            User user = users.get(item.getUserId());
            if (user.getGroupId() != null) {
                continue;
            }
            user.assignGroup(item.getGroupId());
        }
    }

    // 개별 배정 수정 (부원 상세의 "조 바꾸기", 자동 배정 화면의 미배정자 수동 배정이 쓴다).
    // 활동 중(ACTIVE)이고 삭제되지 않은 부원만 받는다. 이미 조가 있는 부원의 조를 바꾸는 것은 허용한다.
    // 다른 조로 옮기면 떠나는 조에서 맡은 조장이나 부조장 자리만 비운다. 앱이 새 조의 조장 지정을 먼저 하고 옮기므로
    // 새 조의 자리는 건드리지 않는다. 같은 조로 옮기는 요청은 아무것도 바꾸지 않는다
    @Transactional
    public void assignMember(Long userId, Long groupId) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."
                ));
        if (user.getDeletedAt() != null) {
            throw new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다.");
        }
        if (user.getStatus() != Status.ACTIVE) {
            throw new BusinessException(
                    "MEMBER_NOT_ACTIVE", "가입이 끝난 부원만 조에 배정할 수 있습니다.");
        }

        groupRepository.findById(groupId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다. "
                ));

        Long leavingGroupId = user.getGroupId();
        if (leavingGroupId != null && !leavingGroupId.equals(groupId)) {
            clearLeaderSlots(leavingGroupId, userId);
        }
        user.assignGroup(groupId);
    }

    // 조 비우기 (미배정으로 되돌리기). 삭제된 계정은 404, 이미 조가 없으면 아무것도 하지 않고 성공한다 (멱등).
    // 가입 전, 불합격 같은 ACTIVE가 아닌 계정도 정리할 수 있게 허용한다.
    // 비우는 부원이 그 조의 조장이나 부조장이면 그 자리도 함께 비운다 (조장이 조원이 아닌 상태로 남지 않게)
    @Transactional
    public void releaseMember(Long userId) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."
                ));
        if (user.getDeletedAt() != null) {
            throw new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다.");
        }
        Long groupId = user.getGroupId();
        if (groupId == null) {
            return;
        }
        clearLeaderSlots(groupId, userId);
        user.assignGroup(null);
    }

    // 이 조에서 이 사람이 맡은 조장, 부조장 자리만 비운다
    private void clearLeaderSlots(Long groupId, Long userId) {
        groupRepository.findById(groupId).ifPresent(group -> {
            if (userId.equals(group.getLeaderUserId())) {
                group.assignLeader(null);
            }
            if (userId.equals(group.getViceLeaderUserId())) {
                group.assignViceLeader(null);
            }
        });
    }

    // 미배정자 목록
    @Transactional
    public List<AssignmentPreviewResponse.UnassignedItem> getUnassignedMembers() {
        DistinctNames names = DistinctNames.load(userRepository);
        return userRepository.findUnassignedMembers()
                .stream()
                .map(user -> AssignmentPreviewResponse.UnassignedItem.builder()
                        .userId(user.getId())
                        .name(user.getName())
                        .distinctName(names.of(user))
                        .reason("NO_AVAILABILITY")
                        .build())
                .toList();
    }

    @Transactional
    public void resetAllAvailability() {
        availabilityRepository.deleteEvery();
    }

    // 새 학기 초기화 영향 요약 (읽기 전용). 실제 초기화(resetSemester)가 세는 것과 같은 조회로 센다
    @Transactional(readOnly = true)
    public SemesterResetSummaryResponse getSemesterResetSummary() {
        int leaders = 0;
        int vices = 0;
        for (Group group : groupRepository.findAll()) {
            if (group.getLeaderUserId() != null) leaders++;
            if (group.getViceLeaderUserId() != null) vices++;
        }
        return SemesterResetSummaryResponse.builder()
                .releasedMemberCount(userRepository.findByGroupIdIsNotNull().size())
                .availabilityCount(availabilityRepository.count())
                .leaderCount(leaders)
                .viceLeaderCount(vices)
                .build();
    }

    // 새 학기 초기화: 전체 부원 조 배정 해제 + 가용 시간 삭제 + 조장/부조장 해제. 전부 한 트랜잭션이다.
    // 활동/참여 기록, 이월, 투표, 정산, 회비, 역할, 상태는 건드리지 않음. 되돌릴 수 없다.
    // 실행한 관리자와 건수를 INFO 로그 한 줄로 남긴다 (개인정보는 남기지 않는다)
    @Transactional
    public SemesterResetResponse resetSemester(Long adminId) {
        userRepository.findAllForUpdate(); // 첫 조회여야 한다
        int released = 0;
        for (User user : userRepository.findByGroupIdIsNotNull()) {
            user.assignGroup(null);
            released++;
        }

        long availabilityDeleted = availabilityRepository.deleteEvery();

        int leadersCleared = 0;
        int vicesCleared = 0;
        for (Group group : groupRepository.findAll()) {
            if (group.getLeaderUserId() != null) leadersCleared++;
            if (group.getViceLeaderUserId() != null) vicesCleared++;
            group.assignLeader(null);
            group.assignViceLeader(null);
        }

        log.info("새 학기 초기화 실행: adminId={}, releasedCount={}, availabilityDeletedCount={}, "
                        + "leaderClearedCount={}, viceLeaderClearedCount={}",
                adminId, released, availabilityDeleted, leadersCleared, vicesCleared);

        return SemesterResetResponse.builder()
                .releasedCount(released)
                .availabilityDeletedCount(availabilityDeleted)
                .leaderClearedCount(leadersCleared)
                .viceLeaderClearedCount(vicesCleared)
                .build();
    }
}
