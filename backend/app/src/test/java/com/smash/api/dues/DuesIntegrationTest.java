package com.smash.api.dues;

import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
import com.smash.domain.dues.DuesPaymentRepository;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;

import java.util.Base64;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 회비 (진짜 DB(H2)): 목록 범위(활동 중이고 삭제되지 않은 계정, 임원 포함, 이름순), 전체 초기화의 건수.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import(DuesService.class)
class DuesIntegrationTest {

    @Autowired DuesService service;
    @Autowired UserRepository userRepository;
    @Autowired DuesPaymentRepository duesRepository;
    @Autowired EntityManager em;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    private int seq = 0;

    private User user(String name, Status status, Role role) {
        seq++;
        return userRepository.save(User.builder()
                .studentNo("2026" + String.format("%04d", seq)).name(name).password("pw")
                .department("체육").phone("010-1111-1111").joinTerm("2026-1")
                .role(role).status(status).build());
    }

    private User member(String name) {
        return user(name, Status.ACTIVE, Role.MEMBER);
    }

    private void reload() {
        em.flush();
        em.clear();
    }

    private List<String> names() {
        reload();
        return service.getAll().stream().map(DuesResponse::getName).toList();
    }

    @Test
    @DisplayName("목록: 활동 중인 부원만 나온다 (가입 전, 불합격, 삭제(탈퇴) 계정은 빠진다)")
    void listOnlyActive() {
        member("활동중");
        user("가입전", Status.PENDING, Role.MEMBER);
        user("불합격", Status.REJECTED, Role.MEMBER);
        member("탈퇴").withdraw();

        assertThat(names()).containsExactly("활동중");
    }

    @Test
    @DisplayName("목록: 활동 중인 임원은 포함된다")
    void listIncludesActiveAdmin() {
        member("부원");
        user("임원", Status.ACTIVE, Role.ADMIN);

        assertThat(names()).containsExactlyInAnyOrder("부원", "임원");
    }

    @Test
    @DisplayName("목록: 이름순(가나다순)이고 이름이 같으면 id순이다")
    void listSortedByName() {
        member("최하린");
        member("강하준");
        User twinA = member("김서연");
        User twinB = member("김서연");

        reload();
        List<DuesResponse> list = service.getAll();

        assertThat(list).extracting(DuesResponse::getName)
                .containsExactly("강하준", "김서연", "김서연", "최하린");
        assertThat(list.get(1).getUserId()).isEqualTo(twinA.getId());
        assertThat(list.get(2).getUserId()).isEqualTo(twinB.getId());
    }

    @Test
    @DisplayName("목록: 응답 필드는 그대로이고 납부한 사람만 isPaid가 true이다")
    void listPaidFlag() {
        User paid = member("가나");
        member("다라");
        service.pay(paid.getId());

        reload();
        List<DuesResponse> list = service.getAll();

        assertThat(list.get(0).isPaid()).isTrue();
        assertThat(list.get(1).isPaid()).isFalse();
        assertThat(list.get(0).getStudentNo()).isNotBlank();
    }

    @Test
    @DisplayName("전체 초기화: 지운 건수를 돌려주고 그 뒤 목록의 납부 상태는 모두 false이다")
    void resetReturnsCountAndClears() {
        User a = member("가나");
        User b = member("나다");
        member("다라");
        service.pay(a.getId());
        service.pay(b.getId());
        reload();

        int deleted = service.reset(11L);

        assertThat(deleted).isEqualTo(2);
        reload();
        assertThat(service.getAll()).allMatch(r -> !r.isPaid());
        assertThat(duesRepository.count()).isZero();
    }

    @Test
    @DisplayName("전체 초기화: 납부 기록이 없으면 0건이다")
    void resetZero() {
        member("가나");
        assertThat(service.reset(11L)).isZero();
    }

    @Test
    @DisplayName("전체 초기화: 활동 중이 아닌 계정의 납부 기록도 함께 지운다 (건수에 포함)")
    void resetCountsRecordsOfInactiveToo() {
        User gone = member("탈퇴예정");
        service.pay(gone.getId());
        gone.withdraw();
        reload();

        assertThat(service.reset(11L)).isEqualTo(1);
    }

    @Test
    @DisplayName("현재 동작 기록: 활동 중이 아닌 계정(가입 전)도 납부 처리와 취소가 된다 (이번에는 바꾸지 않았다)")
    void payForInactiveCurrentBehavior() {
        User pending = user("가입전", Status.PENDING, Role.MEMBER);
        service.pay(pending.getId());
        assertThat(duesRepository.existsByUser(pending)).isTrue();
        service.cancel(pending.getId());
        assertThat(duesRepository.existsByUser(pending)).isFalse();
    }

    @Test
    @DisplayName("납부 처리를 두 번 하면 ALREADY_PAID, 안 낸 사람을 취소하면 NOT_PAID, 없는 부원은 RESOURCE_NOT_FOUND")
    void errorCodes() {
        User u = member("가나");
        service.pay(u.getId());
        assertThat(code(catchThrowable(() -> service.pay(u.getId())))).isEqualTo("ALREADY_PAID");
        service.cancel(u.getId());
        assertThat(code(catchThrowable(() -> service.cancel(u.getId())))).isEqualTo("NOT_PAID");
        assertThat(code(catchThrowable(() -> service.pay(99999L)))).isEqualTo("RESOURCE_NOT_FOUND");
    }

    private String code(Throwable t) {
        assertThat(t).isInstanceOf(BusinessException.class);
        return ((BusinessException) t).getCode();
    }
}
