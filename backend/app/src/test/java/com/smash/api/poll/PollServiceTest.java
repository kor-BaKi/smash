package com.smash.api.poll;

import com.smash.api.fcm.FcmService;
import com.smash.api.fcm.PushData;
import com.smash.api.fcm.PushDispatcher;
import com.smash.common.exception.BusinessException;
import com.smash.domain.poll.Poll;
import com.smash.domain.poll.PollOptionRepository;
import com.smash.domain.poll.PollRepository;
import com.smash.domain.poll.PollVoteRepository;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyMap;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;

@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class PollServiceTest {

    @Mock PollRepository pollRepository;
    @Mock PollOptionRepository pollOptionRepository;
    @Mock PollVoteRepository pollVoteRepository;
    @Mock UserRepository userRepository;
    @Mock FcmService fcmService;
    // 알림은 따로 보내므로, 보낸 것을 보기 전에 dispatcher.shutdown()으로 끝나기를 기다린다
    private final PushDispatcher dispatcher = new PushDispatcher(mock(PlatformTransactionManager.class));
    private PollService pollService;

    private static final Long USER_ID = 1L;
    private static final Long POLL_ID = 10L;

    private Poll saved;

    @AfterEach
    void closeDispatcher() {
        dispatcher.shutdown();
    }

    @BeforeEach
    void setUp() {
        pollService = new PollService(pollRepository, pollOptionRepository, pollVoteRepository, userRepository,
                fcmService, dispatcher);
        User user = mock(User.class);
        given(userRepository.findByIdForUpdate(USER_ID)).willReturn(Optional.of(user));
        given(userRepository.findById(USER_ID)).willReturn(Optional.of(user));

        // 저장된 투표를 그대로 돌려주고, 상세 조회(getDetail)에서도 찾을 수 있게 한다
        given(pollRepository.save(any(Poll.class))).willAnswer(invocation -> {
            saved = invocation.getArgument(0);
            ReflectionTestUtils.setField(saved, "id", POLL_ID);
            return saved;
        });
        given(pollRepository.findById(POLL_ID)).willAnswer(invocation -> Optional.ofNullable(saved));
    }

    private PollRequest request(LocalDateTime closedAt, boolean sendNotification) {
        PollRequest r = mock(PollRequest.class);
        given(r.getTitle()).willReturn("MT 날짜 정하기");
        given(r.getOptions()).willReturn(List.of("토요일", "일요일"));
        given(r.getClosedAt()).willReturn(closedAt);
        given(r.isSendNotification()).willReturn(sendNotification);
        return r;
    }

    private void assertBusiness(Throwable thrown, String code) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo(code);
    }

    @Test
    @DisplayName("과거 마감 시각이면 INVALID_CLOSE_TIME, 읽을 수 있는 문구이고 아무것도 저장하지 않는다")
    void create_pastClosedAt_rejected() {
        PollRequest req = request(LocalDateTime.now().minusHours(1), false);

        Throwable thrown = catchThrowable(() -> pollService.create(USER_ID, req));

        assertBusiness(thrown, "INVALID_CLOSE_TIME");
        assertThat(thrown).hasMessage("마감 시각은 지금보다 이후로 설정해 주세요.");
        verify(pollRepository, never()).save(any());
        verify(pollOptionRepository, never()).save(any());
    }

    @Test
    @DisplayName("방금 지난 시각(1초 전)도 거절한다")
    void create_justPassedClosedAt_rejected() {
        PollRequest req = request(LocalDateTime.now().minusSeconds(1), false);

        assertBusiness(catchThrowable(() -> pollService.create(USER_ID, req)), "INVALID_CLOSE_TIME");
        verify(pollRepository, never()).save(any());
    }

    @Test
    @DisplayName("거절된 요청은 알림을 보내지 않는다")
    void create_pastClosedAt_noNotification() {
        PollRequest req = request(LocalDateTime.now().minusDays(1), true);

        assertBusiness(catchThrowable(() -> pollService.create(USER_ID, req)), "INVALID_CLOSE_TIME");
        verify(fcmService, never()).sendPollNotification(anyString(), anyString(), anyMap());
    }

    @Test
    @DisplayName("미래 마감 시각이면 저장되고 마감 시각이 그대로 응답된다")
    void create_futureClosedAt_saved() {
        LocalDateTime closedAt = LocalDateTime.now().plusDays(1);
        PollRequest req = request(closedAt, false);

        PollResponse res = pollService.create(USER_ID, req);

        verify(pollRepository).save(any(Poll.class));
        assertThat(res.getClosedAt()).isEqualTo(closedAt);
        assertThat(res.isExpired()).isFalse();
    }

    @Test
    @DisplayName("마감 시각이 없으면(수동 종료) 검증 없이 저장된다")
    void create_nullClosedAt_savedAsManualClose() {
        PollRequest req = request(null, false);

        PollResponse res = pollService.create(USER_ID, req);

        verify(pollRepository).save(any(Poll.class));
        assertThat(res.getClosedAt()).isNull();
        assertThat(res.isExpired()).isFalse();
    }

    @Test
    @DisplayName("미래 마감 시각 + 알림 옵션이면 기존처럼 알림을 보낸다")
    void create_futureClosedAt_sendsNotification() {
        PollRequest req = request(LocalDateTime.now().plusHours(3), true);

        pollService.create(USER_ID, req);
        dispatcher.shutdown();

        // 제목과 본문은 그대로, data에는 투표 id가 문자열로 담긴다
        verify(fcmService).sendPollNotification(
                eq("새 투표가 열렸어요"), eq("MT 날짜 정하기"), eq(PushData.poll(POLL_ID)));
    }

    // ===== E8: 알림은 트랜잭션 커밋 뒤에 보낸다 =====

    @Test
    @DisplayName("트랜잭션 안에서는 커밋 전에 알림을 보내지 않고, 커밋 뒤에 보낸다")
    void create_pushIsSentOnlyAfterCommit() {
        TransactionSynchronizationManager.initSynchronization();
        TransactionSynchronizationManager.setActualTransactionActive(true);
        try {
            pollService.create(USER_ID, request(LocalDateTime.now().plusHours(3), true));

            verify(fcmService, never()).sendPollNotification(anyString(), anyString(), anyMap());

            for (TransactionSynchronization sync : TransactionSynchronizationManager.getSynchronizations()) {
                sync.afterCommit();
            }
            dispatcher.shutdown();
            verify(fcmService).sendPollNotification(
                    eq("새 투표가 열렸어요"), eq("MT 날짜 정하기"), eq(PushData.poll(POLL_ID)));
        } finally {
            TransactionSynchronizationManager.clear();
        }
    }

    @Test
    @DisplayName("롤백되면(커밋 콜백이 불리지 않으면) 알림은 가지 않는다")
    void create_rolledBackSendsNoPush() {
        TransactionSynchronizationManager.initSynchronization();
        TransactionSynchronizationManager.setActualTransactionActive(true);
        try {
            pollService.create(USER_ID, request(LocalDateTime.now().plusHours(3), true));
            for (TransactionSynchronization sync : TransactionSynchronizationManager.getSynchronizations()) {
                sync.afterCompletion(TransactionSynchronization.STATUS_ROLLED_BACK);
            }
            dispatcher.shutdown();
            verify(fcmService, never()).sendPollNotification(anyString(), anyString(), anyMap());
        } finally {
            TransactionSynchronizationManager.clear();
        }
    }

    @Test
    @DisplayName("알림 옵션이 꺼져 있으면 커밋 뒤에도 알림을 보내지 않는다")
    void create_noOptionNoPushAfterCommit() {
        TransactionSynchronizationManager.initSynchronization();
        TransactionSynchronizationManager.setActualTransactionActive(true);
        try {
            pollService.create(USER_ID, request(LocalDateTime.now().plusHours(3), false));
            for (TransactionSynchronization sync : TransactionSynchronizationManager.getSynchronizations()) {
                sync.afterCommit();
            }
            dispatcher.shutdown();
            verify(fcmService, never()).sendPollNotification(anyString(), anyString(), anyMap());
        } finally {
            TransactionSynchronizationManager.clear();
        }
    }

    @Test
    @DisplayName("커밋 뒤 알림 전송이 실패해도 예외가 밖으로 나오지 않는다 (이미 저장된 투표 생성은 성공으로 남는다)")
    void create_pushFailureIsSwallowed() {
        doThrow(new RuntimeException("FCM down")).when(fcmService)
                .sendPollNotification(anyString(), anyString(), anyMap());
        TransactionSynchronizationManager.initSynchronization();
        TransactionSynchronizationManager.setActualTransactionActive(true);
        try {
            PollResponse res = pollService.create(USER_ID, request(LocalDateTime.now().plusHours(3), true));
            assertThat(res.getTitle()).isEqualTo("MT 날짜 정하기");

            Throwable thrown = catchThrowable(() -> {
                for (TransactionSynchronization sync : TransactionSynchronizationManager.getSynchronizations()) {
                    sync.afterCommit();
                }
            });
            assertThat(thrown).isNull();
        } finally {
            TransactionSynchronizationManager.clear();
        }
    }

    // ===== E6: 목록의 status 필터 =====

    @Test
    @DisplayName("status가 없으면 기존처럼 전체 목록을 조회한다 (v1 앱과 같은 동작)")
    void getList_noStatus_returnsAll() {
        given(pollRepository.findAllByOrderByCreatedAtDesc()).willReturn(List.of());

        assertThat(pollService.getList(USER_ID, null)).isEmpty();

        verify(pollRepository).findAllByOrderByCreatedAtDesc();
        verify(pollRepository, never()).findOpenOrderByCreatedAtDesc(any());
    }

    @Test
    @DisplayName("status=open이면 진행 중 조회만 쓴다")
    void getList_open_usesOpenQuery() {
        given(pollRepository.findOpenOrderByCreatedAtDesc(any(LocalDateTime.class))).willReturn(List.of());

        assertThat(pollService.getList(USER_ID, "open")).isEmpty();

        verify(pollRepository).findOpenOrderByCreatedAtDesc(any(LocalDateTime.class));
        verify(pollRepository, never()).findAllByOrderByCreatedAtDesc();
    }

    @Test
    @DisplayName("알 수 없는 status는 INVALID_REQUEST로 거절한다 (조용히 전체를 주지 않는다)")
    void getList_unknownStatus_rejected() {
        for (String bad : List.of("closed", "OPEN", "", "all")) {
            Throwable thrown = catchThrowable(() -> pollService.getList(USER_ID, bad));
            assertBusiness(thrown, "INVALID_REQUEST");
        }
        verify(pollRepository, never()).findAllByOrderByCreatedAtDesc();
        verify(pollRepository, never()).findOpenOrderByCreatedAtDesc(any());
    }
}
