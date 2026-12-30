package com.smash.api.poll;

import com.smash.common.DoubleTap;
import com.smash.domain.user.DistinctNames;
import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushData;
import com.smash.api.fcm.PushDispatcher;
import com.smash.common.exception.BusinessException;
import com.smash.domain.poll.*;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class PollService {

    private static final String STATUS_OPEN = "open";

    private final PollRepository pollRepository;
    private final PollOptionRepository pollOptionRepository;
    private final PollVoteRepository pollVoteRepository;
    private final UserRepository userRepository;
    private final FcmService fcmService;
    private final PushDispatcher dispatcher;

    // 투표 생성 (임원)
    @Transactional
    public PollResponse create(Long userId, PollRequest request) {
        validateClosedAt(request.getClosedAt());

        User creator = getUserForUpdate(userId);

        // 단추를 두 번 눌렀으면 먼저 만든 투표를 돌려준다. 알림도 한 번만 간다
        Optional<Poll> tapped = pollRepository
                .findByCreatedByAndTitleAndCreatedAtAfter(creator, request.getTitle(), DoubleTap.since()).stream()
                .filter(p -> isSamePoll(p, request)).findFirst();
        if (tapped.isPresent()) {
            return getDetail(userId, tapped.get().getId());
        }

        Poll poll = pollRepository.save(Poll.builder()
                .title(request.getTitle())
                .description(request.getDescription())
                .isAnonymous(request.isAnonymous())
                .closedAt(request.getClosedAt())
                .createdBy(creator)
                .build());

        List<String> options = request.getOptions();
        for (int i = 0; i < options.size(); i++) {
            pollOptionRepository.save(PollOption.builder()
                    .poll(poll)
                    .content(options.get(i))
                    .orderIndex(i)
                    .build());
        }

        if (request.isSendNotification()) {
            sendPollCreatedPush(poll.getId());
        }

        return getDetail(userId, poll.getId());
    }

    private boolean isSamePoll(Poll poll, PollRequest request) {
        return Objects.equals(poll.getDescription(), request.getDescription())
                && poll.isAnonymous() == request.isAnonymous()
                && Objects.equals(poll.getClosedAt(), request.getClosedAt())
                && pollOptionRepository.findByPollOrderByOrderIndex(poll).stream().map(PollOption::getContent).toList()
                .equals(request.getOptions());
    }

    // 새 투표 알림. 커밋된 뒤에 요청과 따로 보낸다: 알림을 받은 앱이 바로 투표를 조회했을 때
    // 아직 커밋 전이라 투표가 안 보이는 일이 없고, 부원 수만큼 걸리는 발송을 임원이 기다리지 않는다.
    // 롤백되면 알림도 가지 않고, 알림이 실패해도 투표는 저장된 채로 남는다.
    private void sendPollCreatedPush(Long pollId) {
        dispatcher.dispatch("새 투표 알림 pollId=" + pollId, () -> pollRepository.findById(pollId)
                .ifPresent(poll -> fcmService.sendPollNotification(
                        "새 투표가 열렸어요", poll.getTitle(), PushData.poll(pollId))));
    }

    // 마감 시각은 지금보다 이후여야 한다. null이면 수동 종료라서 검증하지 않는다.
    private void validateClosedAt(LocalDateTime closedAt) {
        if (closedAt != null && !closedAt.isAfter(LocalDateTime.now())) {
            throw new BusinessException(
                    "INVALID_CLOSE_TIME", "마감 시각은 지금보다 이후로 설정해 주세요.");
        }
    }

    // 투표 목록 조회. status가 없으면 전체, "open"이면 진행 중인 투표만 (최신순)
    @Transactional(readOnly = true)
    public List<PollResponse> getList(Long userId, String status) {
        List<Poll> polls;
        if (status == null) {
            polls = pollRepository.findAllByOrderByCreatedAtDesc();
        } else if (STATUS_OPEN.equals(status)) {
            polls = pollRepository.findOpenOrderByCreatedAtDesc(LocalDateTime.now());
        } else {
            throw new BusinessException("INVALID_REQUEST", "status는 open만 사용할 수 있습니다.");
        }
        DistinctNames names = DistinctNames.load(userRepository);
        return polls
                .stream()
                .map(poll -> detail(userId, poll, names))
                .toList();
    }

    // 투표 상세 조회
    @Transactional(readOnly = true)
    public PollResponse getDetail(Long userId, Long pollId) {
        return detail(userId, getPoll(pollId), DistinctNames.load(userRepository));
    }

    private PollResponse detail(Long userId, Poll poll, DistinctNames names) {
        List<PollOption> options = pollOptionRepository.findByPollOrderByOrderIndex(poll);

        // 옵션별 투표 수
        Map<Long, Long> voteCounts = new HashMap<>();
        List<Object[]> counts = pollVoteRepository.countByOptionForPoll(poll);
        for (Object[] row : counts) {
            voteCounts.put((Long) row[0], (Long) row[1]);
        }

        // 기명이면 투표자 이름 목록
        Map<Long, List<PollResponse.Voter>> voters = new HashMap<>();
        if (!poll.isAnonymous()) {
            List<PollVote> votes = pollVoteRepository.findByPoll(poll);
            voters = votes.stream()
                    .collect(Collectors.groupingBy(
                            v -> v.getOption().getId(),
                            Collectors.mapping(v -> PollResponse.Voter.builder()
                                    .name(v.getUser().getName()).distinctName(names.of(v.getUser()))
                                    .me(v.getUser().getId().equals(userId)).build(),
                                    Collectors.toList())
                    ));
        }

        // 내가 선택한 옵션
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "사용자를 찾을 수 없습니다."));
        Long myVotedOptionId = pollVoteRepository.findByPollAndUser(poll, user)
                .map(v -> v.getOption().getId())
                .orElse(null);

        return PollResponse.of(poll, options, voteCounts, voters, myVotedOptionId);
    }

    // 투표 참여
    @Transactional
    public PollResponse vote(Long userId, Long pollId, PollVoteRequest request) {
        User user = getUserForUpdate(userId);
        Poll poll = getPoll(pollId);

        if (poll.isExpired()) {
            throw new BusinessException("POLL_CLOSED", "종료된 투표입니다.");
        }

        Optional<PollVote> mine = pollVoteRepository.findByPollAndUser(poll, user);
        if (mine.isPresent()) {
            // 같은 선택지를 두 번 눌렀으면 이미 원하는 결과다
            if (mine.get().getOption().getId().equals(request.getOptionId())) {
                return getDetail(userId, pollId);
            }
            throw new BusinessException("ALREADY_VOTED", "이미 투표했습니다.");
        }

        PollOption option = pollOptionRepository.findById(request.getOptionId())
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 옵션입니다."));

        pollVoteRepository.save(PollVote.builder()
                .poll(poll).option(option).user(user).build());

        return getDetail(userId, pollId);
    }

    @Transactional
    public PollResponse cancelVote(Long userId, Long pollId) {
        User user = getUserForUpdate(userId);
        Poll poll = getPoll(pollId);

        if (poll.isExpired()) {
            throw new BusinessException("POLL_CLOSED", "종료된 투표는 취소할 수 없습니다.");
        }

        // 이미 취소했으면 지울 것이 없고, 그대로 성공이다
        pollVoteRepository.deleteByPollAndUser(poll, user);
        return getDetail(userId, pollId);
    }

    // 투표 수동 종료 (ADMIN)
    @Transactional
    public void close(Long pollId) {
        Poll poll = pollRepository.findByIdForUpdate(pollId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 투표입니다."));
        if (poll.isClosed()) {
            return; // 종료 단추를 두 번 눌렀다
        }
        if (poll.isExpired()) {
            throw new BusinessException("POLL_CLOSED", "이미 종료된 투표입니다.");
        }
        poll.close();
    }



    // 투표를 쓰는 요청의 첫 조회. 같은 사람의 요청이 차례로 처리된다
    private User getUserForUpdate(Long userId) {
        return userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "사용자를 찾을 수 없습니다."));
    }

    private Poll getPoll(Long pollId) {
        return pollRepository.findById(pollId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 투표입니다."));
    }
}
