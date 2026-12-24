package com.smash.auth;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.smash.common.response.ApiResponse;
import com.smash.domain.user.UserRepository;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import lombok.RequiredArgsConstructor;
import org.springframework.http.MediaType;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.security.web.access.AccessDeniedHandler;

import java.io.IOException;
import java.nio.charset.StandardCharsets;

/**
 * 로그인과 권한 오류의 응답. 본문은 다른 오류와 같은 ApiResponse 형식이다.
 * - 로그인하지 않았거나 토큰이 만료, 위조된 요청: 401 UNAUTHORIZED (앱은 401에서만 토큰을 갱신한다)
 * - 로그인했지만 권한이 없는 요청: 403 FORBIDDEN
 * - 토큰의 권한이 지금 계정의 권한과 다르면(임원이 된 직후) 옛 토큰이므로 401이다. 앱이 갱신해서 새 권한으로 다시 부른다.
 *
 * 응답을 여기서 직접 끝낸다. sendError를 쓰면 서버가 /error로 다시 보내는데, 그때는 로그인 정보가 없어 403이 401로 바뀐다.
 */
@RequiredArgsConstructor
public class ApiAuthErrorHandler implements AuthenticationEntryPoint, AccessDeniedHandler {

    private final UserRepository userRepository;
    private final ObjectMapper objectMapper;

    @Override
    public void commence(HttpServletRequest request, HttpServletResponse response, AuthenticationException e)
            throws IOException {
        write(response, HttpServletResponse.SC_UNAUTHORIZED, "UNAUTHORIZED", "로그인이 만료됐어요. 다시 로그인해 주세요.");
    }

    @Override
    public void handle(HttpServletRequest request, HttpServletResponse response, AccessDeniedException e)
            throws IOException {
        if (hasOutdatedRole(SecurityContextHolder.getContext().getAuthentication())) {
            commence(request, response, null);
            return;
        }
        write(response, HttpServletResponse.SC_FORBIDDEN, "FORBIDDEN", "이 작업을 할 권한이 없습니다.");
    }

    /** 권한이 없어 거절된 요청에서만 계정을 한 번 조회한다. 계정이 없으면 쓸 수 없는 토큰이다 */
    private boolean hasOutdatedRole(Authentication authentication) {
        if (authentication == null || !(authentication.getPrincipal() instanceof Long userId)) {
            return true;
        }
        return userRepository.findById(userId)
                .map(user -> authentication.getAuthorities().stream()
                        .noneMatch(a -> a.getAuthority().equals("ROLE_" + user.getRole().name())))
                .orElse(true);
    }

    private void write(HttpServletResponse response, int status, String code, String message) throws IOException {
        response.setStatus(status);
        response.setContentType(MediaType.APPLICATION_JSON_VALUE);
        response.setCharacterEncoding(StandardCharsets.UTF_8.name());
        objectMapper.writeValue(response.getWriter(), ApiResponse.fail(code, message));
    }
}
