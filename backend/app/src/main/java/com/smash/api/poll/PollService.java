package com.smash.api.poll;

import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushData;
import com.smash.common.exception.BusinessException;
import com.smash.domain.poll.*;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.time.LocalDateTime;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Slf4j
public class PollService {

    private static final String STATUS_OPEN = "open";

    private final PollRepository pollRepository;
    private final PollOptionRepository pollOptionRepository;
    private final PollVoteRepository pollVoteRepository;
    private final UserRepository userRepository;
    private final FcmService fcmService;

    // 투표 생성 (임원)
    @Transactional
    public PollResponse create(Long userId, PollRequest request) {
        validateClosedAt(request.getClosedAt());

        User creator = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "사용자를 찾을 수 없습니다."));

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
            sendPollCreatedPush(poll.getId(), request.getTitle());
        }

        return getDetail(userId, poll.getId());
    }

    // 새 투표 알림. 트랜잭션이 커밋된 뒤에 보낸다: 알림을 받은 앱이 바로 투표를 조회했을 때
    // 아직 커밋 전이라 투표가 안 보이는 일이 없게 하기 위해서다. 롤백되면 알림도 가지 않는다.
    // 알림 전송이 실패해도 이미 저장된 투표 생성은 성공으로 남긴다.
    private void sendPollCreatedPush(Long pollId, String title) {
        Runnable send = () -> {
            try {
                fcmService.sendPollNotification(
                        "새 투표가 열렸어요",
                        title,
                        PushData.poll(pollId));
            } catch (RuntimeException e) {
                log.error("투표 알림 전송 실패 - pollId: {}", pollId, e);
            }
        };
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    send.run();
                }
            });
        } else {
            send.run();
        }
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
        return polls
                .stream()
                .map(poll -> getDetail(userId, poll.getId()))
                .toList();
    }

    // 투표 상세 조회
    @Transactional(readOnly = true)
    public PollResponse getDetail(Long userId, Long pollId) {
        Poll poll = getPoll(pollId);
        List<PollOption> options = pollOptionRepository.findByPollOrderByOrderIndex(poll);

        // 옵션별 투표 수
        Map<Long, Long> voteCounts = new HashMap<>();
        List<Object[]> counts = pollVoteRepository.countByOptionForPoll(poll);
        for (Object[] row : counts) {
            voteCounts.put((Long) row[0], (Long) row[1]);
        }

        // 기명이면 투표자 이름 목록
        Map<Long, List<String>> voterNames = new HashMap<>();
        if (!poll.isAnonymous()) {
            List<PollVote> votes = pollVoteRepository.findByPoll(poll);
            voterNames = votes.stream()
                    .collect(Collectors.groupingBy(
                            v -> v.getOption().getId(),
                            Collectors.mapping(v -> v.getUser().getName(), Collectors.toList())
                    ));
        }

        // 내가 선택한 옵션
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "사용자를 찾을 수 없습니다."));
        Long myVotedOptionId = pollVoteRepository.findByPollAndUser(poll, user)
                .map(v -> v.getOption().getId())
                .orElse(null);

        return PollResponse.of(poll, options, voteCounts, voterNames, myVotedOptionId);
    }

    // 투표 참여
    @Transactional
    public PollResponse vote(Long userId, Long pollId, PollVoteRequest request) {
        Poll poll = getPoll(pollId);

        if (poll.isExpired()) {
            throw new BusinessException("POLL_CLOSED", "종료된 투표입니다.");
        }

        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "사용자를 찾을 수 없습니다."));

        if (pollVoteRepository.findByPollAndUser(poll, user).isPresent()) {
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
        Poll poll = getPoll(pollId);

        if (poll.isExpired()) {
            throw new BusinessException("POLL_CLOSED", "종료된 투표는 취소할 수 없습니다.");
        }

        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "사용자를 찾을 수 없습니다."));

        if (pollVoteRepository.findByPollAndUser(poll, user).isEmpty()) {
            throw new BusinessException("NOT_FOUND", "투표한 기록이 없습니다.");
        }

        pollVoteRepository.deleteByPollAndUser(poll, user);
        return getDetail(userId, pollId);
    }

    // 투표 수동 종료 (ADMIN)
    @Transactional
    public void close(Long pollId) {
        Poll poll = getPoll(pollId);
        if (poll.isExpired()) {
            throw new BusinessException("POLL_CLOSED", "이미 종료된 투표입니다.");
        }
        poll.close();
    }



    private Poll getPoll(Long pollId) {
        return pollRepository.findById(pollId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 투표입니다."));
    }
}
