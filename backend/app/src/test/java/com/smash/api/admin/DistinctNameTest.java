package com.smash.api.admin;

import com.smash.auth.LoginAttemptService;
import com.smash.api.auth.WithdrawalService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import java.util.Base64;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/** 구분 이름 정하기, 고치기, 지우기의 규칙 (진짜 DB, 진짜 커밋) */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Transactional(propagation = Propagation.NOT_SUPPORTED)
@Import({AdminMemberService.class, WithdrawalService.class, LoginAttemptService.class})
class DistinctNameTest {

    @Autowired AdminMemberService service;
    @Autowired UserRepository users;
    @Autowired PlatformTransactionManager txManager;
    @MockitoBean PasswordEncoder encoder;
    private int seq;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @AfterEach
    void clean() {
        users.deleteAll();
    }

    private User user(String name, Status status) {
        return users.save(User.builder().studentNo("2026" + ++seq).name(name).password("x")
                .role(Role.MEMBER).status(status).build());
    }

    private String saved(User u) {
        return users.findById(u.getId()).orElseThrow().getDistinctName();
    }

    private void fails(User u, String value, String code) {
        assertThatThrownBy(() -> service.setDistinctName(u.getId(), value))
                .isInstanceOf(BusinessException.class).extracting("code").isEqualTo(code);
    }

    @Test
    @DisplayName("정하고, 고치고, 지운다. 앞뒤 공백은 지운다. 같은 값을 다시 정해도 된다")
    void setChangeClear() {
        User u = user("김민수", Status.ACTIVE);
        service.setDistinctName(u.getId(), "  1학년 체육\u3000");
        assertThat(saved(u)).isEqualTo("1학년 체육");
        service.setDistinctName(u.getId(), "1학년 체육");
        service.setDistinctName(u.getId(), "열글자까지는됩니다요");
        assertThat(saved(u)).isEqualTo("열글자까지는됩니다요");
        service.clearDistinctName(u.getId());
        service.clearDistinctName(u.getId());
        assertThat(saved(u)).isNull();
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"", "   ", "열한글자라서안되는이름", "줄\n바꿈"})
    @DisplayName("비어 있거나 10자를 넘거나 제어 문자가 있으면 INVALID_INPUT이고 저장된 값은 그대로다")
    void invalid(String value) {
        User u = user("김민수", Status.ACTIVE);
        service.setDistinctName(u.getId(), "큰");
        fails(u, value, "INVALID_INPUT");
        assertThat(saved(u)).isEqualTo("큰");
    }

    @Test
    @DisplayName("같은 이름의 활동 중 부원끼리 같은 값이면 DUPLICATE_DISTINCT_NAME(문구에 값 없음). 이름이 다르면 같아도 된다")
    void duplicate() {
        User a = user("김민수", Status.ACTIVE);
        User b = user("김민수", Status.ACTIVE);
        User other = user("박서연", Status.ACTIVE);
        service.setDistinctName(a.getId(), "1학년");
        fails(b, " 1학년 ", "DUPLICATE_DISTINCT_NAME");
        assertThatThrownBy(() -> service.setDistinctName(b.getId(), "1학년")).hasMessageNotContaining("1학년");
        assertThat(saved(b)).isNull();
        service.setDistinctName(other.getId(), "1학년");
        service.clearDistinctName(a.getId());
        service.setDistinctName(b.getId(), "1학년");
    }

    @Test
    @DisplayName("가입 대기는 MEMBER_NOT_ACTIVE, 없거나 삭제된 계정은 RESOURCE_NOT_FOUND")
    void targets() {
        fails(user("대기", Status.PENDING), "큰", "MEMBER_NOT_ACTIVE");
        User gone = user("김민수", Status.ACTIVE);
        service.setDistinctName(gone.getId(), "큰");
        service.deleteMember(gone.getId(), -1L);
        assertThat(saved(gone)).as("삭제할 때 구분 이름도 지운다").isNull();
        fails(gone, "큰", "RESOURCE_NOT_FOUND");
        assertThatThrownBy(() -> service.clearDistinctName(gone.getId())).extracting("code").isEqualTo("RESOURCE_NOT_FOUND");
        assertThatThrownBy(() -> service.clearDistinctName(-5L)).extracting("code").isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("동시 요청: 이름이 같은 두 사람에게 같은 값을 동시에 정하면 하나만 성공한다")
    void concurrent() {
        User a = user("김민수", Status.ACTIVE);
        User b = user("김민수", Status.ACTIVE);
        CompletableFuture<Void> second = new TransactionTemplate(txManager).execute(status -> {
            service.setDistinctName(a.getId(), "1학년");
            CompletableFuture<Void> f = CompletableFuture.runAsync(() -> service.setDistinctName(b.getId(), "1학년"));
            // 첫 요청이 커밋하기 전에는 두 번째가 끝나지 못하고 기다린다
            assertThatThrownBy(() -> f.get(300, TimeUnit.MILLISECONDS))
                    .isInstanceOf(java.util.concurrent.TimeoutException.class);
            return f;
        });
        assertThatThrownBy(second::join).cause().extracting("code").isEqualTo("DUPLICATE_DISTINCT_NAME");
        assertThat(saved(a)).isEqualTo("1학년");
        assertThat(saved(b)).isNull();
    }
}
