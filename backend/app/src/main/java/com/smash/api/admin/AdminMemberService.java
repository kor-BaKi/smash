package com.smash.api.admin;

import com.smash.common.DoubleTap;
import com.smash.domain.user.DistinctNames;
import com.smash.api.auth.MemberRegisterRequest;
import com.smash.api.auth.MemberRegisterResponse;
import com.smash.api.auth.WithdrawalService;
import com.smash.common.exception.BusinessException;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.user.*;
import lombok.RequiredArgsConstructor;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.List;

@Service
@RequiredArgsConstructor
public class AdminMemberService {

    private final UserRepository userRepository;
    private final MemberAvailabilityRepository availabilityRepository;
    private final MemberNoteRepository memberNoteRepository;
    private final GroupRepository groupRepository;
    private final WithdrawalService withdrawalService;

    // A-1. 단건 등록
    @Transactional
    public MemberRegisterResponse registerMember(MemberRegisterRequest request) {
        if (userRepository.existsByStudentNo(request.getStudentNo())) {
            throw new com.smash.common.exception.BusinessException(
                    "ALREADY_REGISTERED", "이미 등록된 학번입니다.");
        }

        User user = User.builder()
                .name(request.getName())
                .studentNo(request.getStudentNo())
                .department(request.getDepartment())
                .phone(request.getPhone())
                .joinTerm(request.getJoinTerm())
                .role(Role.MEMBER)
                .status(Status.PENDING)
                .build();

        User saved;
        try {
            saved = userRepository.saveAndFlush(user);
        } catch (DataIntegrityViolationException e) { // 검사한 뒤에 다른 요청이 먼저 등록했다
            throw new BusinessException("ALREADY_REGISTERED", "이미 등록된 학번입니다.");
        }

        return MemberRegisterResponse.builder()
                .id(saved.getId())
                .name(saved.getName())
                .studentNo(saved.getStudentNo())
                .status(saved.getStatus().name())
                .build();
    }

    // A-2. 대량 등록 (부분 성공)
    public MemberRegisterResponse.BulkResponse registerMembers(
            MemberRegisterRequest.BulkRequest request) {

        List<MemberRegisterResponse> succeeded = new ArrayList<>();
        List<MemberRegisterResponse.FailedItem> failed = new ArrayList<>();

        for (MemberRegisterRequest member : request.getMembers()) {
            try {
                // registerMember() 대신 로직을 직접 실행
                if (userRepository.existsByStudentNo(member.getStudentNo())) {
                    failed.add(MemberRegisterResponse.FailedItem.builder()
                            .studentNo(member.getStudentNo())
                            .reason("ALREADY_REGISTERED")
                            .build());
                    continue;
                }

                User user = User.builder()
                        .name(member.getName())
                        .studentNo(member.getStudentNo())
                        .department(member.getDepartment())
                        .phone(member.getPhone())
                        .joinTerm(member.getJoinTerm())
                        .role(Role.MEMBER)
                        .status(Status.PENDING)
                        .build();

                User saved = userRepository.save(user);
                succeeded.add(MemberRegisterResponse.builder()
                        .id(saved.getId())
                        .name(saved.getName())
                        .studentNo(saved.getStudentNo())
                        .status(saved.getStatus().name())
                        .build());

            } catch (Exception e) {
                failed.add(MemberRegisterResponse.FailedItem.builder()
                        .studentNo(member.getStudentNo())
                        .reason("UNKNOWN_ERROR")
                        .build());
            }
        }

        return MemberRegisterResponse.BulkResponse.builder()
                .succeeded(succeeded)
                .failed(failed)
                .totalRequested(request.getMembers().size())
                .successCount(succeeded.size())
                .build();
    }

    // 지원자 전체 목록 조회 (합격 대기 + 불합격 모두 포함)
    @Transactional(readOnly = true)
    public List<MemberRegisterResponse> getPendingApplicants() {
        return userRepository.findAllApplicants()
                .stream()
                .map(user -> MemberRegisterResponse.builder()
                        .id(user.getId())
                        .name(user.getName())
                        .studentNo(user.getStudentNo())
                        .status(user.getStatus().name())
                        .build())
                .toList();
    }

    // 불합격 처리
    @Transactional
    public void reject(Long userId) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new com.smash.common.exception.BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 지원자입니다."));

        if (user.getStatus() == Status.REJECTED) {
            return; // 단추를 두 번 눌렀다
        }
        if (user.getStatus() != Status.PENDING) {
            throw new com.smash.common.exception.BusinessException(
                    "INVALID_STATUS", "대기 상태인 지원자만 불합격 처리할 수 있습니다.");
        }

        user.reject();
    }

    // 불합격 취소 (다시 PENDING으로 복구)
    @Transactional
    public void restore(Long userId) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new com.smash.common.exception.BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 지원자입니다."));

        if (user.getStatus() == Status.PENDING) {
            return; // 단추를 두 번 눌렀다
        }
        if (user.getStatus() != Status.REJECTED) {
            throw new com.smash.common.exception.BusinessException(
                    "INVALID_STATUS", "불합격 상태인 지원자만 복구할 수 있습니다.");
        }

        user.restorePending();
    }

    // 전체 유저 목록 조회 (탈퇴자 제외)
    @Transactional(readOnly = true)
    public List<MemberRegisterResponse> getAllMembers() {
        DistinctNames names = DistinctNames.load(userRepository);
        return userRepository.findAllMembers()
                .stream()
                .map(user -> MemberRegisterResponse.builder()
                        .id(user.getId())
                        .name(user.getName())
                        .distinctName(names.of(user))
                        .savedDistinctName(user.getDistinctName())
                        .hasSameName(names.hasSameName(user))
                        .studentNo(user.getStudentNo())
                        .status(user.getStatus().name())
                        .role(user.getRole().name())
                        .groupId(user.getGroupId())
                        .build())
                .toList();
    }

    // 특정 조 소속 부원 목록
    @Transactional(readOnly = true)
    public List<MemberRegisterResponse> getGroupMembers(Long groupId) {
        DistinctNames names = DistinctNames.load(userRepository);
        return userRepository.findByGroupId(groupId)
                .stream()
                .map(user -> MemberRegisterResponse.builder()
                        .id(user.getId())
                        .name(user.getName())
                        .distinctName(names.of(user))
                        .savedDistinctName(user.getDistinctName())
                        .hasSameName(names.hasSameName(user))
                        .studentNo(user.getStudentNo())
                        .status(user.getStatus().name())
                        .role(user.getRole().name())
                        .build())
                .toList();
    }

    @Transactional
    public void deleteMember(Long userId, Long adminId) {
        assertNotSelf(userId, adminId);
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 부원입니다."
                ));
        withdrawalService.eraseAccount(user);
    }

    // 가입 대기 계정(PENDING, REJECTED)만 지운다. 가입 대기 목록(GET /admin/members/pending)에 나오는 사람과 같은 기준이다.
    // 활동 중인 부원(ACTIVE)은 이 경로로 지울 수 없다 (기존 deleteMember는 ACTIVE도 지우므로 그대로 둔다).
    // 지우는 효과(익명화 등)는 deleteMember와 같은 WithdrawalService.eraseAccount를 쓴다.
    @Transactional
    public void deletePendingMember(Long userId, Long adminId) {
        assertNotSelf(userId, adminId);
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 지원자입니다."));
        if (user.getDeletedAt() != null) {
            throw new BusinessException("ALREADY_DELETED", "이미 삭제된 계정입니다.");
        }
        if (user.getStatus() != Status.PENDING && user.getStatus() != Status.REJECTED) {
            throw new BusinessException(
                    "MEMBER_NOT_PENDING",
                    "가입 대기 중인 계정만 지울 수 있습니다. 이미 가입한 부원은 부원 관리에서 처리해 주세요.");
        }
        withdrawalService.eraseAccount(user);
    }

    // 임원이 자기 자신을 지우는 요청은 막는다 (본인은 설정의 회원 탈퇴를 이용한다)
    private void assertNotSelf(Long userId, Long adminId) {
        if (userId.equals(adminId)) {
            throw new BusinessException(
                    "INVALID_REQUEST", "본인 계정은 설정의 회원 탈퇴를 이용해 주세요."
            );
        }
    }
    // 부원 상세 조회
    @Transactional(readOnly = true)
    public MemberDetailResponse getMember(Long userId, Long adminId) {
        User member = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 부원입니다."));
        User admin = userRepository.findById(adminId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 임원입니다."));
        Group group = member.getGroupId() != null
                ? groupRepository.findById(member.getGroupId()).orElse(null)
                : null;
        List<MemberNote> notes =
                memberNoteRepository.findByMemberAndAdminOrderByCreatedAtAsc(
                        member, admin);
        return MemberDetailResponse.of(member, group, notes, DistinctNames.load(userRepository));
    }

    // 권한 변경
    @Transactional
    public void changeRole(Long userId, String role) {
        userRepository.findAllForUpdate(); // 임원 둘이 서로를 바꿔도 마지막 임원 검사가 차례로 돌게 한다. 첫 조회여야 한다
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 부원입니다."));
        Role newRole = Role.valueOf(role);
        // 마지막 임원을 임원이 아닌 역할로 내리면 관리자가 없어진다. 삭제·탈퇴와 같은 기준(isLastAdmin)으로 막는다.
        // 활동 중인 임원에게만 적용한다 (삭제된 계정과 가입 대기 계정은 지금처럼 바뀐다)
        if (user.getRole() == Role.ADMIN && newRole != Role.ADMIN
                && user.getDeletedAt() == null && user.getStatus() == Status.ACTIVE
                && withdrawalService.isLastAdmin(user)) {
            throw new BusinessException(
                    "LAST_ADMIN", "마지막 임원은 일반 부원으로 바꿀 수 없습니다. 다른 임원을 먼저 지정해 주세요.");
        }
        // 임원이 아니게 되면 조장/부조장 자리도 함께 비운다 (조장과 부조장은 임원만 맡을 수 있다). 같은 트랜잭션이다
        if (user.getRole() == Role.ADMIN && newRole != Role.ADMIN) {
            for (Group group : groupRepository.findByLeaderUserId(userId)) {
                group.assignLeader(null);
            }
            for (Group group : groupRepository.findByViceLeaderUserId(userId)) {
                group.assignViceLeader(null);
            }
        }
        user.changeRole(newRole);
    }

    // 개인 메모 추가
    @Transactional
    public void addNote(Long memberId, Long adminId, String content) {
        User member = userRepository.findByIdForUpdate(memberId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 부원입니다."));
        User admin = userRepository.findById(adminId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 임원입니다."));
        if (memberNoteRepository.existsByMemberAndAdminAndContentAndCreatedAtAfter(
                member, admin, content, DoubleTap.since())) {
            return; // 단추를 두 번 눌렀다
        }
        memberNoteRepository.save(
                MemberNote.builder()
                        .member(member)
                        .admin(admin)
                        .content(content)
                        .build()
        );
    }

    // 개인 메모 삭제
    @Transactional
    public void deleteNote(Long noteId) {
        memberNoteRepository.deleteById(noteId);
    }

    // 부원 정보 수정
    @Transactional
    public void updateMemberInfo(Long userId, UpdateMemberInfoRequest request) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 부원입니다."));
        user.updateInfo(request.getDepartment(), request.getPhone());
    }

    // 구분 이름 정하기, 고치기. 같은 이름이 없어도 미리 정할 수 있다 (보여 주는 것은 같은 이름이 있을 때만).
    // 활동 중인 부원을 먼저 잠가서, 같은 이름의 두 사람에게 동시에 같은 값을 정하는 요청도 하나만 성공한다
    @Transactional
    public void setDistinctName(Long userId, String value) {
        String distinctName = value == null ? "" : value.strip();
        if (distinctName.isEmpty() || distinctName.codePointCount(0, distinctName.length()) > 10
                || distinctName.chars().anyMatch(Character::isISOControl)) {
            throw new BusinessException("INVALID_INPUT", "구분 이름은 1~10자로 입력해 주세요.");
        }
        List<User> active = userRepository.findAllActiveForUpdate();
        User user = active.stream().filter(u -> u.getId().equals(userId)).findFirst().orElse(null);
        if (user == null) {
            requireMember(userId);
            throw new BusinessException("MEMBER_NOT_ACTIVE", "활동 중인 부원에게만 구분 이름을 정할 수 있습니다.");
        }
        boolean taken = active.stream().anyMatch(u -> !u.getId().equals(userId)
                && u.getName().equals(user.getName()) && distinctName.equals(u.getDistinctName()));
        if (taken) {
            throw new BusinessException(
                    "DUPLICATE_DISTINCT_NAME", "이름이 같은 다른 부원이 이미 쓰고 있는 구분 이름입니다.");
        }
        user.changeDistinctName(distinctName);
    }

    // 구분 이름 지우기 (이미 없으면 아무것도 하지 않고 성공한다)
    @Transactional
    public void clearDistinctName(Long userId) {
        requireMember(userId).changeDistinctName(null);
    }

    private User requireMember(Long userId) {
        return userRepository.findByIdForUpdate(userId)
                .filter(u -> u.getDeletedAt() == null)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 부원입니다."));
    }
}
