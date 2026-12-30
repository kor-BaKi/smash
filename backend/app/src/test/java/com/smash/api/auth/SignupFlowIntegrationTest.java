package com.smash.api.auth;

import com.smash.api.admin.AdminMemberService;
import com.smash.api.application.ApplicationFormRequest;
import com.smash.api.application.ApplicationService;
import com.smash.api.application.ApplicationSubmitRequest;
import com.smash.auth.JwtProvider;
import com.smash.auth.LoginAttemptService;
import com.smash.auth.SignupAttemptService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
import com.smash.domain.application.*;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.invite.InviteCode;
import com.smash.domain.invite.InviteCodeRepository;
import com.smash.domain.user.*;
import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

import java.lang.reflect.Field;
import java.time.LocalDateTime;
import java.util.Base64;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;

/**
 * 진짜 DB(H2)에서 탈퇴, 재지원, 합격, 가입 흐름과 임원이 가입 전 계정을 삭제했을 때를 확인한다.
 * 테스트마다 롤백되는 트랜잭션 안에서 서비스를 차례로 부른다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({
    AuthService.class, ApplicationService.class, WithdrawalService.class, AdminMemberService.class,
    LoginAttemptService.class, SignupAttemptService.class, RecentRefreshes.class, SignupFlowIntegrationTest.Config.class
})
class SignupFlowIntegrationTest {

    static class Config {
        @Bean
        PasswordEncoder passwordEncoder() {
            return new BCryptPasswordEncoder();
        }
    }

    private static final String CODE = "ABCD1234";
    private static final String IP = "203.0.113.7";
    private static final String STUDENT_NO = "2026101001";

    @Autowired AuthService authService;
    @Autowired ApplicationService applicationService;
    @Autowired WithdrawalService withdrawalService;
    @Autowired AdminMemberService adminMemberService;
    @Autowired UserRepository userRepository;
    @Autowired ApplicationRepository applicationRepository;
    @Autowired ApplicationFormRepository formRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired InviteCodeRepository inviteCodeRepository;
    @Autowired MemberAvailabilityRepository availabilityRepository;
    @Autowired EntityManager em;
    @MockitoBean JwtProvider jwtProvider;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @BeforeEach
    void setUp() {
        when(jwtProvider.generateAccessToken(any(), any(), any())).thenReturn("access");
        when(jwtProvider.generateRefreshToken(any())).thenReturn("refresh");
        groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_13_15).build());
        inviteCodeRepository.save(InviteCode.builder().code(CODE).build());
    }

    private static void set(Object target, String field, Object value) {
        try {
            Field f = target.getClass().getDeclaredField(field);
            f.setAccessible(true);
            f.set(target, value);
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    private static SignupRequest signupRequest(String code, String studentNo) {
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

    private static ApplicationSubmitRequest submitRequest(String name, String studentNo, String department, String phone) {
        try {
            ApplicationSubmitRequest r = ApplicationSubmitRequest.class.getDeclaredConstructor().newInstance();
            set(r, "name", name);
            set(r, "studentNo", studentNo);
            set(r, "department", department);
            set(r, "phone", phone);
            var a = new ApplicationSubmitRequest.AvailabilityRequest();
            set(a, "dayOfWeek", DayOfWeek.MON);
            set(a, "timeSlot", TimeSlot.SLOT_13_15);
            set(r, "availabilities", List.of(a));
            set(r, "answers", List.of());
            return r;
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    private ApplicationForm activeForm() {
        return formRepository.save(ApplicationForm.builder().isActive(true).build());
    }

    /** 옛 활성 부원과 그 사람의 옛 지원서(합격) */
    private User oldMemberWithApplication(ApplicationForm form) {
        User old = userRepository.save(User.builder()
                .studentNo(STUDENT_NO).name("옛이름").password("oldpw").department("옛학과").phone("010-0000-0000")
                .joinTerm("2025-1").role(Role.MEMBER).status(Status.ACTIVE).build());
        old.assignGroup(5L);
        Application oldApp = applicationRepository.save(Application.builder()
                .form(form).name("옛이름").studentNo(STUDENT_NO).department("옛학과").phone("010-0000-0000")
                .availabilities("MON:SLOT_13_15").build());
        oldApp.accept();
        em.flush();
        return old;
    }

    private void assertReappliedAndSignedUp(User old) {
        Application fresh = applicationRepository.findByStudentNo(STUDENT_NO).get(0);
        assertThat(fresh.getStatus()).isEqualTo(ApplicationStatus.PENDING);

        applicationService.accept(fresh.getId());
        User created = userRepository.findByStudentNo(STUDENT_NO).orElseThrow();
        assertThat(created.getId()).isNotEqualTo(old.getId());
        assertThat(created.getStatus()).isEqualTo(Status.PENDING);

        AuthResponse response = authService.signup(signupRequest(CODE, STUDENT_NO), IP);
        assertThat(response.getAccessToken()).isEqualTo("access");

        em.flush();
        em.clear();
        User signedUp = userRepository.findByStudentNo(STUDENT_NO).orElseThrow();
        assertThat(signedUp.getStatus()).isEqualTo(Status.ACTIVE);
        assertThat(signedUp.getDeletedAt()).isNull();
        assertThat(signedUp.getName()).isEqualTo("새이름");
        assertThat(signedUp.getDepartment()).isEqualTo("새학과");
        assertThat(signedUp.getPhone()).isEqualTo("010-9999-9999");
        assertThat(signedUp.getGroupId()).as("이전 조 소속이 이어지지 않는다").isNull();
        assertThat(signedUp.getJoinTerm()).as("이전 가입 학기가 이어지지 않는다").isNull();
        assertThat(signedUp.getRole()).isEqualTo(Role.MEMBER);

        User oldAfter = userRepository.findById(old.getId()).orElseThrow();
        assertThat(oldAfter.getStudentNo()).isEqualTo("withdrawn-" + old.getId());
        assertThat(oldAfter.getName()).isEqualTo("탈퇴한 회원");
        assertThat(oldAfter.getDeletedAt()).isNotNull();
        assertThat(oldAfter.getPassword()).isNull();
        assertThat(availabilityRepository.findAll()).allSatisfy(a ->
                assertThat(a.getUser().getId()).as("가능 요일은 새 계정에만 있다").isEqualTo(signedUp.getId()));
    }

    @Test
    @DisplayName("활성 부원 탈퇴 → 같은 폼에 같은 학번으로 다시 지원 → 합격 → 가입 성공 (새 계정은 이전 정보와 이어지지 않는다)")
    void withdrawThenReapplySameForm() {
        ApplicationForm form = activeForm();
        User old = oldMemberWithApplication(form);
        withdrawalService.eraseAccount(old);
        em.flush();

        applicationService.submit(submitRequest("새이름", STUDENT_NO, "새학과", "010-9999-9999"));
        em.flush();

        assertReappliedAndSignedUp(old);
    }

    @Test
    @DisplayName("활성 부원 탈퇴 → 새 학기 폼을 만들어 같은 학번으로 지원 → 합격 → 가입 성공")
    void withdrawThenReapplyNewForm() {
        ApplicationForm form = activeForm();
        User old = oldMemberWithApplication(form);
        withdrawalService.eraseAccount(old);
        em.flush();

        ApplicationFormRequest formRequest = new ApplicationFormRequest();
        set(formRequest, "startDate", LocalDateTime.now().minusDays(1));
        set(formRequest, "endDate", LocalDateTime.now().plusDays(30));
        set(formRequest, "copyQuestions", false);
        applicationService.createForm(formRequest);
        applicationService.toggleForm(true);
        em.flush();

        applicationService.submit(submitRequest("새이름", STUDENT_NO, "새학과", "010-9999-9999"));
        em.flush();

        assertReappliedAndSignedUp(old);
    }

    @Test
    @DisplayName("탈퇴하지 않은 부원이 같은 학번으로 다시 지원해도 합격할 수 없다 (이미 부원)")
    void activeMemberCannotBeAcceptedAgain() {
        ApplicationForm form = activeForm();
        userRepository.save(User.builder().studentNo(STUDENT_NO).name("현재 부원").password("pw").department("d")
                .phone("p").role(Role.MEMBER).status(Status.ACTIVE).build());
        applicationService.submit(submitRequest("다시지원", STUDENT_NO, "학과", "010-1"));
        em.flush();
        Application app = applicationRepository.findByStudentNo(STUDENT_NO).get(0);

        Throwable e = catchThrowable(() -> applicationService.accept(app.getId()));

        assertThat(e).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) e).getCode()).isEqualTo("ALREADY_EXISTS");
        assertThat(app.getStatus()).isEqualTo(ApplicationStatus.PENDING);
        assertThat(form.isActive()).isTrue();
    }

    // ------------------------------------------------------------ 임원이 가입 전 계정을 삭제

    private User registerPending(String studentNo) {
        MemberRegisterRequest r = new MemberRegisterRequest();
        set(r, "name", "가입대기");
        set(r, "studentNo", studentNo);
        set(r, "department", "체육");
        set(r, "phone", "010-1234-0000");
        set(r, "joinTerm", "2026-2");
        var res = adminMemberService.registerMember(r);
        return userRepository.findById(res.getId()).orElseThrow();
    }

    private User admin() {
        return userRepository.save(User.builder().studentNo("ADMIN1").name("임원").password("pw").department("d")
                .phone("p").role(Role.ADMIN).status(Status.ACTIVE).build());
    }

    @Test
    @DisplayName("임원이 가입 전 계정을 삭제하면 그 학번(withdrawn-id)으로 가입할 수 없고, 원래 학번으로도 가입할 수 없다")
    void adminDeletesPending_cannotSignUp() {
        User admin = admin();
        User pending = registerPending("2026555");
        Long id = pending.getId();
        adminMemberService.deleteMember(id, admin.getId());
        em.flush();

        User deleted = userRepository.findById(id).orElseThrow();
        assertThat(deleted.getStatus()).as("삭제해도 상태는 PENDING 그대로").isEqualTo(Status.PENDING);
        assertThat(deleted.getDeletedAt()).isNotNull();

        Throwable viaWithdrawnNo = catchThrowable(() -> authService.signup(signupRequest(CODE, "withdrawn-" + id), IP));
        Throwable viaOriginalNo = catchThrowable(() -> authService.signup(signupRequest(CODE, "2026555"), IP));
        assertThat(viaWithdrawnNo).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) viaWithdrawnNo).getCode()).isEqualTo("STUDENT_NO_NOT_FOUND");
        assertThat(((BusinessException) viaOriginalNo).getCode()).isEqualTo("STUDENT_NO_NOT_FOUND");
        assertThat(userRepository.findById(id).orElseThrow().getStatus()).isEqualTo(Status.PENDING);
        assertThat(userRepository.findById(id).orElseThrow().getPassword()).isNull();
    }

    @Test
    @DisplayName("임원이 삭제한 가입 전 계정은 가입 대기 목록(GET /admin/members/pending)과 전체 부원 목록에 나오지 않는다")
    void adminDeletesPending_notListed() {
        User admin = admin();
        User keep = registerPending("2026556");
        User gone = registerPending("2026557");
        adminMemberService.deleteMember(gone.getId(), admin.getId());
        em.flush();

        List<String> pendingNos = adminMemberService.getPendingApplicants().stream().map(r -> r.getStudentNo()).toList();
        assertThat(pendingNos).contains("2026556");
        assertThat(pendingNos).doesNotContain("2026557", "withdrawn-" + gone.getId());
        assertThat(adminMemberService.getAllMembers().stream().map(r -> r.getStudentNo()))
                .doesNotContain("2026557", "withdrawn-" + gone.getId());
        assertThat(keep.getStatus()).isEqualTo(Status.PENDING);
    }

    @Test
    @DisplayName("삭제한 뒤 같은 학번을 다시 직접 등록하면 새 가입 전 계정이 목록에 나오고 가입된다")
    void adminDeletesPending_thenRegisterAgain() {
        User admin = admin();
        User first = registerPending("2026558");
        adminMemberService.deleteMember(first.getId(), admin.getId());
        em.flush();

        User second = registerPending("2026558");
        assertThat(second.getId()).isNotEqualTo(first.getId());
        assertThat(adminMemberService.getPendingApplicants().stream().map(r -> r.getStudentNo())).contains("2026558");
        assertThat(authService.signup(signupRequest(CODE, "2026558"), IP)).isNotNull();
    }

    // ------------------------------------------------------------ 가입코드

    @Test
    @DisplayName("비활성으로 바꾼 가입코드로는 가입할 수 없다 (실제 조회)")
    void inactiveInviteCode_rejected() {
        registerPending("2026559");
        InviteCode code = inviteCodeRepository.findAll().get(0);
        code.toggleActive(false);
        em.flush();

        Throwable e = catchThrowable(() -> authService.signup(signupRequest(CODE, "2026559"), IP));
        assertThat(((BusinessException) e).getCode()).isEqualTo("INVALID_INVITE_CODE");

        code.toggleActive(true);
        em.flush();
        assertThat(authService.signup(signupRequest(CODE, "2026559"), IP)).isNotNull();
    }
}
