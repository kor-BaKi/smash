
package com.smash.api.auth;

import com.smash.auth.JwtProvider;
import com.smash.auth.LoginAttemptService;
import com.smash.auth.SignupAttemptService;
import com.smash.common.exception.BusinessException;
import com.smash.domain.invite.InviteCodeRepository;
import com.smash.domain.token.RefreshToken;
import com.smash.domain.token.RefreshTokenRepository;
import com.smash.domain.user.FcmTokenRepository;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.LocalDateTime;
import java.util.HexFormat;
import java.util.Optional;

@Service
@RequiredArgsConstructor
public class AuthService {

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtProvider jwtProvider;
    private final InviteCodeRepository inviteCodeRepository;
    private final RefreshTokenRepository refreshTokenRepository;
    private final FcmTokenRepository fcmTokenRepository;
    private final LoginAttemptService loginAttemptService;
    private final SignupAttemptService signupAttemptService;
    private final RecentRefreshes recentRefreshes;


    /**
     * 가입: 임원이 미리 만든 계정(합격이나 직접 등록으로 생긴 가입 전 계정)을 가입코드와 학번으로 활성화한다.
     * 실패한 시도는 학번과 요청자 IP 기준으로 세고, 많으면 잠시 막는다 (성공한 가입은 세지 않는다).
     * [clientIp]는 요청자의 IP이고 알 수 없으면 null이다 (그러면 학번 기준만 쓴다)
     */
    @Transactional
    public AuthResponse signup(SignupRequest request, String clientIp) {
        String studentNo = request.getStudentNo();

        if (signupAttemptService.isLocked(studentNo, clientIp)) {
            throw new BusinessException(
                    "TOO_MANY_ATTEMPTS", "가입 시도가 너무 많습니다. 잠시 후 시도해 주세요."
            );
        }

        AuthResponse response;
        try {
            response = doSignup(request);
        } catch (BusinessException e) {
            signupAttemptService.recordFailure(studentNo, clientIp);
            throw e;
        }
        signupAttemptService.recordSuccess(studentNo);
        return response;
    }

    private AuthResponse doSignup(SignupRequest request) {
        // 계정을 먼저 잠근다: 같은 계정의 가입과 로그인이 차례로 처리된다. 없는 학번이라는 답은 가입코드를 확인한 뒤에 한다
        Optional<User> locked = userRepository.findByStudentNoForUpdate(request.getStudentNo());

        inviteCodeRepository.findByCodeAndIsActiveTrue(request.getCode())
                .orElseThrow(() -> new BusinessException(
                        "INVALID_INVITE_CODE", "유효하지 않은 가입코드입니다."
                ));

        User user = locked
                .orElseThrow(() -> new BusinessException(
                        "STUDENT_NO_NOT_FOUND", "사전 등록된 학번이 없습니다."));

        // 삭제(탈퇴, 내보내기)된 계정은 없는 계정과 같게 거절한다 (학번이 있었는지 알려 주지 않는다).
        // 삭제된 가입 전 계정은 학번이 withdrawn-{id}로 바뀌고 상태는 그대로이므로 이 검사가 없으면 가입이 통과한다
        if (user.getDeletedAt() != null) {
            throw new BusinessException(
                    "STUDENT_NO_NOT_FOUND", "사전 등록된 학번이 없습니다.");
        }

        if (user.getStatus() == Status.ACTIVE) {
            throw new BusinessException("ALREADY_REGISTERED", "이미 가입된 학번입니다.");
        }

        if (user.getStatus() == Status.REJECTED) {
            throw new BusinessException(
                    "NOT_ALLOWED", "가입할 수 없는 계정입니다. 임원에게 문의해 주세요."
            );
        }

        user.signup(passwordEncoder.encode(request.getPassword()));

        return buildAuthResponse(user);
    }

    @Transactional
    public AuthResponse login(LoginRequest request) {
        String attemptKey = request.getStudentNo();

        if (loginAttemptService.isLocked(attemptKey)) {
            throw new BusinessException(
                    "TOO_MANY_ATTEMPTS", "로그인 시도가 너무 많습니다. 잠시 후 시도해 주세요."
            );
        }

        User user = userRepository.findByStudentNoForUpdate(request.getStudentNo())
                .orElseThrow(() -> {
                    loginAttemptService.recordFailure(attemptKey);
                    return new BusinessException(
                            "STUDENT_NO_NOT_FOUND", "학번 또는 비밀번호가 올바르지 않습니다."
                    );
                });

        if (!passwordEncoder.matches(request.getPassword(), user.getPassword())) {
            loginAttemptService.recordFailure(attemptKey);
            throw new BusinessException(
                    "INVALID_PASSWORD", "학번 또는 비밀번호가 올바르지 않습니다."
            );
        }

        loginAttemptService.recordSuccess(attemptKey);

        if (user.getStatus() != Status.ACTIVE) {
            throw new BusinessException(
                    "NOT_ACTIVE", "가입이 완료되지 않은 계정입니다."
            );
        }

        // 새로 로그인하면 옛 기기는 로그아웃되므로 알림도 끊는다. 이 기기의 토큰은 로그인한 앱이 바로 다시 등록한다.
        // 아래에서 로그인 유지 정보를 읽기 전에 지운다: 먼저 읽으면 겹친 토큰 저장 때문에 MariaDB가 1020 오류를 낼 수 있다
        fcmTokenRepository.deleteAllOfUser(user.getId());

        return buildAuthResponse(user);
    }

    private AuthResponse buildAuthResponse(User user) {
        String refreshToken = jwtProvider.generateRefreshToken(user.getId());

        // Refresh Token 서버 저장 (있으면 교체, 없으면 새로 생성)
        LocalDateTime expiresAt = LocalDateTime.now()
                .plusSeconds(jwtProvider.getRefreshExpiration() / 1000);

        String hashedToken = hash(refreshToken);
        String accessToken = jwtProvider.generateAccessToken(
                user.getId(), user.getRole().name(), RefreshToken.sessionIdOf(hashedToken));

        refreshTokenRepository.findByUserId(user.getId())
                .ifPresentOrElse(
                        existing -> existing.rotate(hashedToken, expiresAt),
                        () -> refreshTokenRepository.save(
                                RefreshToken.builder()
                                        .userId(user.getId())
                                        .token(hashedToken)
                                        .expiresAt(expiresAt)
                                        .build())
                );

        return AuthResponse.builder()
                .accessToken(accessToken)
                .refreshToken(refreshToken)
                .user(AuthResponse.UserInfo.builder()
                        .id(user.getId())
                        .name(user.getName())
                        .role(user.getRole().name())
                        .groupId(user.getGroupId())
                        .build())
                .build();
    }

    // 토큰 재발급
    @Transactional
    public AuthResponse refresh(String refreshToken) {

        if (!jwtProvider.isValid(refreshToken) || !jwtProvider.isRefreshToken(refreshToken)) {
            throw new BusinessException("INVALID_REFRESH_TOKEN", "유효하지 않는 리프레시 토큰입니다.");
        }
        /*
            두 가지를 모두 확인합니다:

            1. isValid(refreshToken)
               → 서명이 유효한지, 만료되지 않았는지
               → 위조된 토큰이면 false

            2. isRefreshToken(refreshToken)
               → typ 클레임이 "refresh"인지
               → Access Token을 여기에 넣으면 false

            둘 중 하나라도 false면 예외 발생
         */

        // 계정을 먼저 잠근다: 겹친 갱신은 앞 요청이 끝난 뒤의 값을 읽는다
        userRepository.findByIdForUpdate(jwtProvider.getUserId(refreshToken));

        // 서버에 저장된 토큰과 비교
        String oldHash = hash(refreshToken);
        Optional<RefreshToken> found = refreshTokenRepository.findByToken(oldHash);
        if (found.isEmpty()) {
            // 방금 같은 토큰으로 갱신했으면 그때의 답을 다시 준다. 여기서 401을 주면 앱이 로그아웃한다.
            // 그 답의 토큰이 지금도 저장돼 있을 때만 준다 (그 사이에 로그아웃했거나 다시 로그인했으면 거절)
            return recentRefreshes.find(oldHash)
                    .filter(r -> refreshTokenRepository.findByToken(hash(r.getRefreshToken())).isPresent())
                    .orElseThrow(() -> new BusinessException(
                            "INVALID_REFRESH_TOKEN", "유효하지 않는 리프레시 토큰입니다."));
        }
        RefreshToken stored = found.get();

        // JWT 유효성 검증
        if (!jwtProvider.isValid(refreshToken)) {
            refreshTokenRepository.delete(stored);
            throw new BusinessException("INVALID_REFRESH_TOKEN", "만료된 리프레시 토큰입니다.");
        }

        // 새 토큰 발급
        Long userId = jwtProvider.getUserId(refreshToken);
        User user = userRepository.findById(userId).orElseThrow(() -> new BusinessException(
                "RESOURCE_NOT_FOUND", "유저를 찾을 수 없습니다."
        ));

        String newRefreshToken = jwtProvider.generateRefreshToken(user.getId());
        String newHash = hash(newRefreshToken);
        String newAccessToken = jwtProvider.generateAccessToken(
                user.getId(), user.getRole().name(), RefreshToken.sessionIdOf(newHash)
        );

        LocalDateTime expiresAt = LocalDateTime.now()
                .plusSeconds(jwtProvider.getRefreshExpiration() / 1000);

        // 기존 토큰 교체
        stored.rotate(newHash, expiresAt);

        AuthResponse response = AuthResponse.builder()
                .accessToken(newAccessToken)
                .refreshToken(newRefreshToken)
                .user(AuthResponse.UserInfo.builder()
                        .id(user.getId())
                        .name(user.getName())
                        .role(user.getRole().name())
                        .groupId(user.getGroupId())
                        .build())
                .build();
        recentRefreshes.remember(oldHash, response);
        return response;
    }

    // 로그아웃
    @Transactional
    public void logout(Long userId) {
        refreshTokenRepository.deleteByUserId(userId);
    }

    @Transactional(readOnly = true)
    public AuthResponse.UserInfo getMe(Long userId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "유저를 찾을 수 없습니다."
                ));
        return AuthResponse.UserInfo.builder()
                .id(user.getId())
                .name(user.getName())
                .role(user.getRole().name())
                .groupId(user.getGroupId())
                .build();
    }

    // 비밀번호 변경
    @Transactional
    public void changePassword(Long userId, ChangePasswordRequest request) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "사용자를 찾을 수 없습니다."
                ));

        if (!passwordEncoder.matches(request.getCurrentPassword(), user.getPassword())) {
            throw new BusinessException("INVALID_PASSWORD", "현재 비밀번호가 올바르지 않습니다.");
        }

        user.changePassword(passwordEncoder.encode(request.getNewPassword()));
    }

    private String hash(String token) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256"); // MessageDigest : Java 표준 라이브러리의 해시 함수 클래스, getInstance("SHA-256"): SHA-256 알고리즘으로 초기화
            byte[] hashBytes = digest.digest(token.getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(hashBytes);
        } catch (NoSuchAlgorithmException e) {
            throw new RuntimeException("SHA-256 알고리즘을 찾을 수 없습니다.", e);
        }
    }
    /*
        SHA-256:
          어떤 길이의 입력이든 256비트(32바이트) 고정 길이 출력
          같은 입력 → 항상 같은 출력
          출력값으로 입력값 복원 불가 (단방향)
     */
}