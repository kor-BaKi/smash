package com.smash.api.member;

import com.smash.api.admin.AdminMemberController;
import com.smash.api.admin.AdminMemberService;
import com.smash.api.group.GroupController;
import com.smash.api.group.GroupService;
import com.smash.auth.JwtAuthenticationFilter;
import com.smash.auth.JwtProvider;
import com.smash.common.exception.BusinessException;
import com.smash.common.exception.GlobalExceptionHandler;
import com.smash.config.SecurityConfig;
import com.smash.domain.user.Role;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.util.List;
import java.util.Optional;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 구분 이름과 조 편성표 API의 권한과 오류 코드 (서비스는 목) */
@WebMvcTest({AdminMemberController.class, GroupController.class})
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class MemberFeaturesWebTest {

    private static final String PATH = "/api/v1/admin/members/5/distinct-name";

    @Autowired MockMvc mvc;
    @MockitoBean AdminMemberService members;
    @MockitoBean GroupService groups;
    @MockitoBean JwtProvider jwtProvider;
    @MockitoBean UserRepository userRepository;

    @BeforeEach
    void tokens() {
        token("admin", 11L, "ADMIN");
        token("member", 22L, "MEMBER");
        when(userRepository.findById(22L)).thenReturn(Optional.of(User.builder().role(Role.MEMBER).build()));
    }

    private void token(String token, Long id, String role) {
        when(jwtProvider.isValid(token)).thenReturn(true);
        when(jwtProvider.isAccessToken(token)).thenReturn(true);
        when(jwtProvider.getUserId(token)).thenReturn(id);
        when(jwtProvider.getRole(token)).thenReturn(role);
    }

    private static MockHttpServletRequestBuilder as(String token, MockHttpServletRequestBuilder request) {
        return request.header("Authorization", "Bearer " + token);
    }

    private static MockHttpServletRequestBuilder putName() {
        return put(PATH).contentType(MediaType.APPLICATION_JSON).content("{\"distinctName\":\"1학년\"}");
    }

    @Test
    @DisplayName("구분 이름은 임원만 바꾼다: 부원은 403, 비로그인은 401이고 서비스를 부르지 않는다")
    void adminOnly() throws Exception {
        for (var request : List.of(putName(), delete(PATH))) {
            mvc.perform(request).andExpect(status().isUnauthorized());
        }
        for (var request : List.of(as("member", putName()), as("member", delete(PATH)))) {
            mvc.perform(request).andExpect(status().isForbidden());
        }
        verifyNoInteractions(members);

        mvc.perform(as("admin", putName())).andExpect(status().isOk());
        verify(members).setDistinctName(5L, "1학년");
        mvc.perform(as("admin", delete(PATH))).andExpect(status().isOk());
        verify(members).clearDistinctName(5L);
    }

    @Test
    @DisplayName("같은 이름끼리 겹치면 409 DUPLICATE_DISTINCT_NAME")
    void duplicate() throws Exception {
        doThrow(new BusinessException("DUPLICATE_DISTINCT_NAME", "이미 쓰고 있습니다."))
                .when(members).setDistinctName(any(), any());
        mvc.perform(as("admin", putName())).andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("DUPLICATE_DISTINCT_NAME"));
    }

    @Test
    @DisplayName("편성표: 비로그인 401, 부원 200(내 id로 조회), 활동 중이 아니면 403 NOT_ACTIVE")
    void roster() throws Exception {
        mvc.perform(get("/api/v1/groups/roster")).andExpect(status().isUnauthorized());
        when(groups.getRoster(22L)).thenReturn(List.of());
        mvc.perform(as("member", get("/api/v1/groups/roster"))).andExpect(status().isOk());
        verify(groups).getRoster(22L);
        when(groups.getRoster(22L)).thenThrow(new BusinessException("NOT_ACTIVE", "가입이 완료되지 않은 계정입니다."));
        mvc.perform(as("member", get("/api/v1/groups/roster"))).andExpect(status().isForbidden())
                .andExpect(jsonPath("$.error.code").value("NOT_ACTIVE"));
    }
}
