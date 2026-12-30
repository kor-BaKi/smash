package com.smash.api.auth;

import com.smash.auth.JwtProvider;
import com.smash.auth.LoginAttemptService;
import com.smash.auth.SignupAttemptService;
import com.smash.common.exception.BusinessException;
import com.smash.domain.invite.InviteCode;
import com.smash.domain.invite.InviteCodeRepository;
import com.smash.domain.token.RefreshTokenRepository;
import com.smash.domain.user.FcmTokenRepository;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.lang.reflect.Constructor;
import java.lang.reflect.Field;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/** 가입(AuthService.signup)의 결과와 오류 코드, 삭제된 계정 거절, 시도 제한 (서비스 단위 테스트) */
class AuthServiceSignupTest {

    static class MutableClock extends Clock {
        Instant now = Instant.parse("2026-12-15T00:00:00Z");

        void advance(Duration d) {
            now = now.plus(d);
        }

        @Override
        public ZoneId getZone() {
            return ZoneOffset.UTC;
        }

        @Override
        public Clock withZone(ZoneId zone) {
            return this;
        }

        @Override
        public Instant instant() {
            return now;
        }
    }

    private static final String CODE = "ABCD1234";
    private static final String IP = "203.0.113.7";

    private UserRepository userRepository;
    private InviteCodeRepository inviteCodeRepository;
    private PasswordEncoder passwordEncoder;
    private MutableClock clock;
    private AuthService service;

    @BeforeEach
    void setUp() throws Exception {
        userRepository = mock(UserRepository.class);
        inviteCodeRepository = mock(InviteCodeRepository.class);
        passwordEncoder = mock(PasswordEncoder.class);
        JwtProvider jwtProvider = mock(JwtProvider.class);
        RefreshTokenRepository refreshTokenRepository = mock(RefreshTokenRepository.class);
        clock = new MutableClock();
        Constructor<SignupAttemptService> ctor = SignupAttemptService.class.getDeclaredConstructor(Clock.class);
        ctor.setAccessible(true);
        SignupAttemptService attempts = ctor.newInstance(clock);

        when(passwordEncoder.encode(any())).thenReturn("encoded");
        when(jwtProvider.generateAccessToken(any(), any(), any())).thenReturn("access");
        when(jwtProvider.generateRefreshToken(any())).thenReturn("refresh");
        when(inviteCodeRepository.findByCodeAndIsActiveTrue(CODE))
                .thenReturn(Optional.of(InviteCode.builder().code(CODE).build()));

        service = new AuthService(userRepository, passwordEncoder, jwtProvider, inviteCodeRepository,
                refreshTokenRepository, mock(FcmTokenRepository.class), new LoginAttemptService(), attempts, new RecentRefreshes());
    }

    private static void set(Object target, String field, Object value) throws Exception {
        Field f = target.getClass().getDeclaredField(field);
        f.setAccessible(true);
        f.set(target, value);
    }

    private static SignupRequest request(String code, String studentNo) {
        try {
            SignupRequest r = SignupRequest.class.getDeclaredConstructor().newInstance();
            set(r, "code", code);
            set(r, "studentNo", studentNo);
            set(r, "password", "abcd1234");
            return r;
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    private User user(String studentNo, Status status) {
        User u = User.builder().studentNo(studentNo).name("김가입").department("체육").phone("010-1")
                .role(Role.MEMBER).status(status).build();
        when(userRepository.findByStudentNoForUpdate(studentNo)).thenReturn(Optional.of(u));
        return u;
    }

    private BusinessException failure(SignupRequest r) {
        Throwable t = catchThrowable(() -> service.signup(r, IP));
        assertThat(t).isInstanceOf(BusinessException.class);
        return (BusinessException) t;
    }

    @Test
    @DisplayName("가입 전(PENDING) 계정은 가입되어 활성이 되고 비밀번호가 저장된다")
    void pending_succeeds() {
        User u = user("2026001", Status.PENDING);
        AuthResponse response = service.signup(request(CODE, "2026001"), IP);
        assertThat(u.getStatus()).isEqualTo(Status.ACTIVE);
        assertThat(u.getPassword()).isEqualTo("encoded");
        assertThat(response.getAccessToken()).isEqualTo("access");
    }

    @Test
    @DisplayName("학번의 계정이 없으면 STUDENT_NO_NOT_FOUND (새로 만들지 않는다)")
    void unknownStudentNo_rejected() {
        when(userRepository.findByStudentNoForUpdate("2026999")).thenReturn(Optional.empty());
        BusinessException e = failure(request(CODE, "2026999"));
        assertThat(e.getCode()).isEqualTo("STUDENT_NO_NOT_FOUND");
        verify(userRepository, never()).save(any());
    }

    @Test
    @DisplayName("이미 활성인 계정은 ALREADY_REGISTERED")
    void active_rejected() {
        user("2026001", Status.ACTIVE);
        assertThat(failure(request(CODE, "2026001")).getCode()).isEqualTo("ALREADY_REGISTERED");
    }

    @Test
    @DisplayName("불합격(REJECTED) 계정은 NOT_ALLOWED이고 활성이 되지 않는다")
    void rejected_rejected() {
        User u = user("2026001", Status.REJECTED);
        assertThat(failure(request(CODE, "2026001")).getCode()).isEqualTo("NOT_ALLOWED");
        assertThat(u.getStatus()).isEqualTo(Status.REJECTED);
    }

    @Test
    @DisplayName("삭제된 가입 전 계정(학번 withdrawn-id)은 없는 계정과 같은 오류와 같은 문구로 거절하고 활성이 되지 않는다")
    void deletedPending_rejectedLikeUnknown() throws Exception {
        User u = User.builder().studentNo("2026001").name("김가입").department("체육").phone("010-1")
                .role(Role.MEMBER).status(Status.PENDING).build();
        set(u, "id", 7L);
        u.withdraw(); // 학번이 withdrawn-7이 되고 deletedAt이 채워지며 상태는 PENDING 그대로
        assertThat(u.getStatus()).isEqualTo(Status.PENDING);
        when(userRepository.findByStudentNoForUpdate("withdrawn-7")).thenReturn(Optional.of(u));

        BusinessException deleted = failure(request(CODE, "withdrawn-7"));
        when(userRepository.findByStudentNoForUpdate("2026999")).thenReturn(Optional.empty());
        BusinessException unknown = failure(request(CODE, "2026999"));

        assertThat(deleted.getCode()).isEqualTo("STUDENT_NO_NOT_FOUND");
        assertThat(deleted.getCode()).isEqualTo(unknown.getCode());
        assertThat(deleted.getMessage()).isEqualTo(unknown.getMessage());
        assertThat(u.getStatus()).isEqualTo(Status.PENDING);
        assertThat(u.getPassword()).isNull();
    }

    @Test
    @DisplayName("삭제된 계정의 학번을 새로 합격한 사람이 쓰면(삭제 표시 없는 새 계정) 가입된다")
    void newAccountWithSameOriginalStudentNo_succeeds() {
        // 옛 계정은 withdrawn-7로 바뀌어 있으므로 원래 학번으로 찾으면 새 계정만 나온다
        User fresh = user("2026001", Status.PENDING);
        service.signup(request(CODE, "2026001"), IP);
        assertThat(fresh.getStatus()).isEqualTo(Status.ACTIVE);
        assertThat(fresh.getDeletedAt()).isNull();
    }

    @Test
    @DisplayName("잘못된 가입코드는 있는 학번이든 없는 학번이든 똑같이 INVALID_INVITE_CODE다 (학번이 있는지 알려 주지 않는다)")
    void wrongCode_sameAnswerForAnyStudentNo() {
        User user = user("2026001", Status.PENDING);
        assertThat(failure(request("WRONG000", "2026001")).getCode()).isEqualTo("INVALID_INVITE_CODE");
        assertThat(failure(request("WRONG000", "2026999")).getCode()).isEqualTo("INVALID_INVITE_CODE");
        assertThat(user.getStatus()).isEqualTo(Status.PENDING);
    }

    @Test
    @DisplayName("비활성 가입코드는 조회되지 않아 INVALID_INVITE_CODE (활성 코드만 찾는다)")
    void inactiveCode_rejected() {
        when(inviteCodeRepository.findByCodeAndIsActiveTrue("OFF00000")).thenReturn(Optional.empty());
        user("2026001", Status.PENDING);
        assertThat(failure(request("OFF00000", "2026001")).getCode()).isEqualTo("INVALID_INVITE_CODE");
        verify(inviteCodeRepository).findByCodeAndIsActiveTrue("OFF00000");
    }

    // ------------------------------------------------------------ 시도 제한

    @Test
    @DisplayName("같은 학번으로 4번 실패해도 맞는 가입은 된다 (제한 직전)")
    void fourFailures_stillAllowed() {
        for (int i = 0; i < 4; i++) failure(request("WRONG000", "2026001"));
        user("2026001", Status.PENDING);
        assertThat(service.signup(request(CODE, "2026001"), IP)).isNotNull();
    }

    @Test
    @DisplayName("같은 학번으로 5번 실패하면 이후에는 맞는 가입코드와 가입 전 계정이어도 TOO_MANY_ATTEMPTS")
    void fiveFailures_locksStudent() {
        for (int i = 0; i < 5; i++) failure(request("WRONG000", "2026001"));
        User u = user("2026001", Status.PENDING);
        BusinessException e = failure(request(CODE, "2026001"));
        assertThat(e.getCode()).isEqualTo("TOO_MANY_ATTEMPTS");
        assertThat(u.getStatus()).isEqualTo(Status.PENDING);
    }

    @Test
    @DisplayName("잠긴 동안에는 가입코드나 학번을 검사하지 않는다 (맞았는지 알려 주지 않는다)")
    void locked_doesNotRevealAnything() {
        for (int i = 0; i < 5; i++) failure(request("WRONG000", "2026001"));
        org.mockito.Mockito.clearInvocations(userRepository, inviteCodeRepository);
        failure(request(CODE, "2026001"));
        verify(inviteCodeRepository, never()).findByCodeAndIsActiveTrue(any());
        verify(userRepository, never()).findByStudentNoForUpdate(any());
    }

    @Test
    @DisplayName("10분이 지나면 다시 가입할 수 있다")
    void unlocksAfterTenMinutes() {
        for (int i = 0; i < 5; i++) failure(request("WRONG000", "2026001"));
        user("2026001", Status.PENDING);
        assertThat(failure(request(CODE, "2026001")).getCode()).isEqualTo("TOO_MANY_ATTEMPTS");
        clock.advance(Duration.ofMinutes(11));
        assertThat(service.signup(request(CODE, "2026001"), IP)).isNotNull();
    }

    /** 학번 첫 글자로 계정 종류를 정한다: N 없음, A 활성, R 불합격, D 삭제된 가입 전 계정, 그 밖에는 가입 전 계정 */
    private void stubByPrefix() throws Exception {
        User deleted = User.builder().studentNo("D1").name("x").department("y").phone("z")
                .role(Role.MEMBER).status(Status.PENDING).build();
        set(deleted, "id", 9L);
        deleted.withdraw();
        when(userRepository.findByStudentNoForUpdate(any())).thenAnswer(inv -> {
            String s = inv.getArgument(0);
            return switch (s.charAt(0)) {
                case 'N' -> Optional.<User>empty();
                case 'A' -> Optional.of(User.builder().studentNo(s).name("a").department("d").phone("p").role(Role.MEMBER).status(Status.ACTIVE).build());
                case 'R' -> Optional.of(User.builder().studentNo(s).name("a").department("d").phone("p").role(Role.MEMBER).status(Status.REJECTED).build());
                case 'D' -> Optional.of(deleted);
                default -> Optional.of(User.builder().studentNo(s).name("a").department("d").phone("p").role(Role.MEMBER).status(Status.PENDING).build());
            };
        });
    }

    @Test
    @DisplayName("없는 학번, 이미 가입, 불합격, 삭제된 계정, 잘못된 가입코드 시도가 모두 IP 실패로 센다 (같은 IP에서 20번이면 막힘)")
    void everyBusinessFailureCountsTowardIp() throws Exception {
        stubByPrefix();
        // 학번은 매번 다르게 해서 학번 기준에는 걸리지 않게 한다 (D는 같은 삭제 계정을 가리키지만 요청 학번 문자열은 다르다)
        for (int i = 0; i < 4; i++) failure(request(CODE, "N" + i));
        for (int i = 0; i < 4; i++) failure(request(CODE, "A" + i));
        for (int i = 0; i < 4; i++) failure(request(CODE, "R" + i));
        for (int i = 0; i < 4; i++) failure(request(CODE, "D" + i));
        for (int i = 0; i < 4; i++) failure(request("WRONG000", "P" + i));
        assertThat(failure(request(CODE, "P-valid")).getCode()).isEqualTo("TOO_MANY_ATTEMPTS");
    }

    @Test
    @DisplayName("한 번이라도 모자라면(19번) 막히지 않는다")
    void nineteenFailuresStillAllowed() throws Exception {
        stubByPrefix();
        for (int i = 0; i < 4; i++) failure(request(CODE, "N" + i));
        for (int i = 0; i < 4; i++) failure(request(CODE, "A" + i));
        for (int i = 0; i < 4; i++) failure(request(CODE, "R" + i));
        for (int i = 0; i < 4; i++) failure(request(CODE, "D" + i));
        for (int i = 0; i < 3; i++) failure(request("WRONG000", "P" + i));
        assertThat(service.signup(request(CODE, "P-valid"), IP)).isNotNull();
    }

    @Test
    @DisplayName("같은 IP에서 서로 다른 학번으로 20번 실패하면 다른 학번의 맞는 가입도 TOO_MANY_ATTEMPTS")
    void twentyFailuresFromOneIp_locksIp() {
        for (int i = 0; i < 20; i++) failure(request("WRONG000", "S" + i));
        user("2026001", Status.PENDING);
        assertThat(failure(request(CODE, "2026001")).getCode()).isEqualTo("TOO_MANY_ATTEMPTS");
        // 다른 IP에서는 된다
        assertThat(service.signup(request(CODE, "2026001"), "198.51.100.9")).isNotNull();
    }

    @Test
    @DisplayName("IP를 모르면 학번 기준만 쓴다 (서로 다른 학번 실패가 많아도 막지 않는다)")
    void unknownIp_onlyStudentLimit() {
        for (int i = 0; i < 30; i++) {
            Throwable t = catchThrowable(() -> service.signup(request("WRONG000", "S" + System.nanoTime()), null));
            assertThat(t).isInstanceOf(BusinessException.class);
            assertThat(((BusinessException) t).getCode()).isEqualTo("INVALID_INVITE_CODE");
        }
    }

    @Test
    @DisplayName("성공한 가입은 세지 않는다: 같은 IP에서 서로 다른 학번 30명이 성공해도 IP가 막히지 않는다")
    void successesAreNotCounted() {
        for (int i = 0; i < 30; i++) {
            user("OK" + i, Status.PENDING);
            service.signup(request(CODE, "OK" + i), IP);
        }
        user("OK-last", Status.PENDING);
        assertThat(service.signup(request(CODE, "OK-last"), IP)).isNotNull();
    }

    @Test
    @DisplayName("검증 실패(요청 형식)는 서비스에 오지 않으므로 세지 않는다: 가입 요청 본문 필드는 code, studentNo, password뿐")
    void requestFieldsUnchanged() {
        var names = java.util.Arrays.stream(SignupRequest.class.getDeclaredFields()).map(Field::getName).toList();
        assertThat(names).containsExactlyInAnyOrder("code", "studentNo", "password");
    }
}
