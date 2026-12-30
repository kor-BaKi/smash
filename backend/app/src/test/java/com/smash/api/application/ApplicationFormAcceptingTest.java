package com.smash.api.application;

import com.smash.common.exception.BusinessException;
import com.smash.domain.application.Application;
import com.smash.domain.application.ApplicationAnswerRepository;
import com.smash.domain.application.ApplicationForm;
import com.smash.domain.application.ApplicationFormRepository;
import com.smash.domain.application.ApplicationMemoRepository;
import com.smash.domain.application.ApplicationRepository;
import com.smash.domain.application.FormQuestionRepository;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;

/**
 * 접수 기간 판정: accepting = isActive 이고, 시작 시각 이상이고(정각 포함), 마감 시각 미만이다(정각은 닫힘).
 * 시계는 고정 시계를 주입해 경계 시각을 정확히 시험한다
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class ApplicationFormAcceptingTest {

    static final LocalDateTime START = LocalDateTime.of(2026, 12, 1, 9, 0, 0);
    static final LocalDateTime END = LocalDateTime.of(2026, 12, 20, 18, 0, 0);

    @Mock ApplicationFormRepository formRepository;
    @Mock FormQuestionRepository questionRepository;
    @Mock ApplicationRepository applicationRepository;
    @Mock ApplicationAnswerRepository answerRepository;
    @Mock ApplicationMemoRepository memoRepository;
    @Mock UserRepository userRepository;
    @Mock MemberAvailabilityRepository availabilityRepository;
    @Mock GroupRepository groupRepository;

    ApplicationService serviceAt(LocalDateTime now) {
        // 고정 시계: LocalDateTime.now(clock)이 [now] 그대로가 되도록 UTC로 만든다
        Clock clock = Clock.fixed(now.toInstant(ZoneOffset.UTC), ZoneId.of("UTC"));
        return new ApplicationService(formRepository, questionRepository, applicationRepository,
                answerRepository, userRepository, availabilityRepository, groupRepository,
                memoRepository, clock);
    }

    static ApplicationForm form(boolean active, LocalDateTime start, LocalDateTime end) {
        return ApplicationForm.builder().isActive(active).startDate(start).endDate(end).build();
    }

    // ---------------------------------------------------------------- 엔티티 판정

    @Test
    @DisplayName("기간이 없으면 accepting은 isActive와 같다")
    void noPeriod_followsIsActive() {
        LocalDateTime now = LocalDateTime.of(2030, 1, 1, 0, 0);
        assertThat(form(true, null, null).isAcceptingAt(now)).isTrue();
        assertThat(form(false, null, null).isAcceptingAt(now)).isFalse();
    }

    @Test
    @DisplayName("마감 전은 열림, 마감 시각 정각은 닫힘, 마감 후는 닫힘")
    void endBoundary() {
        ApplicationForm f = form(true, null, END);
        assertThat(f.isAcceptingAt(END.minusSeconds(1))).isTrue();
        assertThat(f.isAcceptingAt(END)).isFalse();
        assertThat(f.isAcceptingAt(END.plusSeconds(1))).isFalse();
        assertThat(f.availabilityAt(END)).isEqualTo(ApplicationForm.Availability.ENDED);
    }

    @Test
    @DisplayName("시작 시각 정각은 열림, 시작 전은 닫힘")
    void startBoundary() {
        ApplicationForm f = form(true, START, null);
        assertThat(f.isAcceptingAt(START.minusSeconds(1))).isFalse();
        assertThat(f.availabilityAt(START.minusSeconds(1)))
                .isEqualTo(ApplicationForm.Availability.NOT_STARTED);
        assertThat(f.isAcceptingAt(START)).isTrue();
        assertThat(f.isAcceptingAt(START.plusSeconds(1))).isTrue();
    }

    @Test
    @DisplayName("시작과 마감이 모두 있으면 그 사이만 열림")
    void betweenStartAndEnd() {
        ApplicationForm f = form(true, START, END);
        assertThat(f.isAcceptingAt(LocalDateTime.of(2026, 12, 10, 12, 0))).isTrue();
        assertThat(f.isAcceptingAt(LocalDateTime.of(2026, 11, 30, 12, 0))).isFalse();
        assertThat(f.isAcceptingAt(LocalDateTime.of(2026, 12, 21, 12, 0))).isFalse();
    }

    @Test
    @DisplayName("isActive가 꺼져 있으면 기간 안이어도 닫힘")
    void inactive_closedEvenInsidePeriod() {
        ApplicationForm f = form(false, START, END);
        LocalDateTime inside = LocalDateTime.of(2026, 12, 10, 12, 0);
        assertThat(f.isAcceptingAt(inside)).isFalse();
        assertThat(f.availabilityAt(inside)).isEqualTo(ApplicationForm.Availability.INACTIVE);
    }

    // ---------------------------------------------------------------- 서비스: 제출과 웹 폼 조회

    ApplicationSubmitRequest request() {
        ApplicationSubmitRequest r = new ApplicationSubmitRequest();
        org.springframework.test.util.ReflectionTestUtils.setField(r, "name", "김동현");
        org.springframework.test.util.ReflectionTestUtils.setField(r, "studentNo", "2020012060");
        org.springframework.test.util.ReflectionTestUtils.setField(r, "department", "디지털보안학과");
        org.springframework.test.util.ReflectionTestUtils.setField(r, "phone", "010-1234-5678");
        ApplicationSubmitRequest.AvailabilityRequest a = new ApplicationSubmitRequest.AvailabilityRequest();
        org.springframework.test.util.ReflectionTestUtils.setField(a, "dayOfWeek", com.smash.domain.group.DayOfWeek.MON);
        org.springframework.test.util.ReflectionTestUtils.setField(a, "timeSlot",
                com.smash.domain.group.TimeSlot.SLOT_13_15);
        org.springframework.test.util.ReflectionTestUtils.setField(r, "availabilities", List.of(a));
        return r;
    }

    @BeforeEach
    void stubSave() {
        given(applicationRepository.existsByFormAndStudentNo(any(), any())).willReturn(false);
        given(applicationRepository.save(any())).willAnswer(i -> i.getArgument(0));
    }

    void latest(ApplicationForm f) {
        latestForm(f);
    }

    @Test
    @DisplayName("마감 시각 정각과 마감 후의 제출은 FORM_NOT_ACTIVE로 거절되고 저장하지 않는다")
    void submit_afterEnd_rejected() {
        latest(form(true, START, END));
        for (LocalDateTime now : List.of(END, END.plusHours(1))) {
            assertThatThrownBy(() -> serviceAt(now).submit(request()))
                    .isInstanceOf(BusinessException.class)
                    .hasMessage("지원 기간이 종료되었습니다.")
                    .extracting(e -> ((BusinessException) e).getCode()).isEqualTo("FORM_NOT_ACTIVE");
        }
        verify(applicationRepository, never()).save(any());
    }

    @Test
    @DisplayName("시작 전 제출은 FORM_NOT_ACTIVE로 거절되고 문구가 다르다")
    void submit_beforeStart_rejected() {
        latest(form(true, START, END));
        assertThatThrownBy(() -> serviceAt(START.minusSeconds(1)).submit(request()))
                .isInstanceOf(BusinessException.class)
                .hasMessage("아직 지원 기간이 아닙니다.")
                .extracting(e -> ((BusinessException) e).getCode()).isEqualTo("FORM_NOT_ACTIVE");
    }

    @Test
    @DisplayName("isActive가 꺼져 있으면 기간 안이어도 거절되고 기존 문구를 쓴다")
    void submit_inactive_rejected() {
        latest(form(false, START, END));
        assertThatThrownBy(() -> serviceAt(START.plusDays(1)).submit(request()))
                .isInstanceOf(BusinessException.class)
                .hasMessage("현재 지원 기간이 아닙니다.");
    }

    @Test
    @DisplayName("기간 안과 시작 시각 정각의 제출은 받는다")
    void submit_inside_accepted() {
        latest(form(true, START, END));
        serviceAt(START).submit(request());
        serviceAt(END.minusSeconds(1)).submit(request());
        verify(applicationRepository, org.mockito.Mockito.times(2)).save(any());
    }

    @Test
    @DisplayName("웹 폼 조회(getActiveForm)도 같은 판정으로 거절한다")
    void getActiveForm_sameRule() {
        latest(form(true, START, END));
        assertThatThrownBy(() -> serviceAt(END).getActiveForm())
                .isInstanceOf(BusinessException.class)
                .hasMessage("지원 기간이 종료되었습니다.");
        assertThatThrownBy(() -> serviceAt(START.minusSeconds(1)).getActiveForm())
                .isInstanceOf(BusinessException.class)
                .hasMessage("아직 지원 기간이 아닙니다.");
        assertThat(serviceAt(START).getActiveForm().isAccepting()).isTrue();
    }

    // ---------------------------------------------------------------- 서비스: 관리 응답

    @Test
    @DisplayName("관리 조회 응답의 accepting은 판정 값이고 기존 필드는 그대로이다")
    void getForm_acceptingValue() {
        ApplicationForm f = form(true, START, END);
        latest(f);
        given(questionRepository.findByFormOrderByOrderIndex(any())).willReturn(List.of());

        ApplicationFormResponse inside = serviceAt(START.plusDays(1)).getForm();
        assertThat(inside.isAccepting()).isTrue();
        assertThat(inside.isActive()).isTrue();
        assertThat(inside.getStartDate()).isEqualTo(START);
        assertThat(inside.getEndDate()).isEqualTo(END);

        ApplicationFormResponse after = serviceAt(END).getForm();
        assertThat(after.isAccepting()).isFalse();
        assertThat(after.isActive()).as("서버가 isActive를 자동으로 바꾸지 않는다").isTrue();
    }

    @Test
    @DisplayName("관리 응답은 JSON에 accepting과 isActive를 함께 담는다")
    void getForm_jsonFields() throws Exception {
        latest(form(true, null, null));
        given(questionRepository.findByFormOrderByOrderIndex(any())).willReturn(List.of());
        var json = new com.fasterxml.jackson.databind.ObjectMapper()
                .registerModule(new com.fasterxml.jackson.datatype.jsr310.JavaTimeModule())
                .valueToTree(serviceAt(START).getForm());
        assertThat(json.has("accepting")).isTrue();
        assertThat(json.has("isActive")).isTrue();
        assertThat(json.get("accepting").asBoolean()).isTrue();
    }

    @Test
    @DisplayName("마감 후 임원이 접수를 켜도 기간이 그대로면 닫혀 있고, 기간을 비우면 다시 열린다")
    void reopenAfterEnd_needsPeriodChange() {
        ApplicationForm f = form(false, START, END);
        latest(f);
        given(questionRepository.findByFormOrderByOrderIndex(any())).willReturn(List.of());
        LocalDateTime after = END.plusDays(3);
        ApplicationService service = serviceAt(after);

        service.toggleForm(true);
        assertThat(f.isActive()).isTrue();
        assertThat(service.getForm().isAccepting()).as("기간이 그대로이면 켜도 닫힘").isFalse();
        assertThatThrownBy(() -> service.submit(request())).isInstanceOf(BusinessException.class);

        service.updateFormPeriod(periodRequest(null, null));
        assertThat(service.getForm().isAccepting()).as("기간을 비우면 다시 받는다").isTrue();
        service.submit(request());

        service.updateFormPeriod(periodRequest(START, after.plusDays(1)));
        assertThat(service.getForm().isAccepting()).as("마감을 뒤로 미루면 다시 받는다").isTrue();
    }

    ApplicationFormRequest periodRequest(LocalDateTime s, LocalDateTime e) {
        ApplicationFormRequest r = new ApplicationFormRequest();
        org.springframework.test.util.ReflectionTestUtils.setField(r, "startDate", s);
        org.springframework.test.util.ReflectionTestUtils.setField(r, "endDate", e);
        return r;
    }

    @Test
    @DisplayName("이미 받은 지원서는 마감 뒤에도 목록에서 그대로 보인다")
    void existingApplications_unaffected() {
        ApplicationForm f = form(true, START, END);
        latest(f);
        Application app = Application.builder().form(f).name("김동현").studentNo("2020012060")
                .department("디지털보안학과").phone("010-1234-5678").availabilities("MON:SLOT_13_15").build();
        org.springframework.test.util.ReflectionTestUtils.setField(app, "status",
                com.smash.domain.application.ApplicationStatus.PENDING);
        given(applicationRepository.findByFormOrderByCreatedAtDesc(any())).willReturn(List.of(app));

        List<ApplicationResponse> list = serviceAt(END.plusDays(10)).getApplications();
        assertThat(list).hasSize(1);
    }

    /** 가장 최근 양식. 읽는 요청과 쓰는 요청(잠금)이 다른 조회를 쓴다 */
    private void latestForm(ApplicationForm form) {
        org.mockito.Mockito.lenient().when(formRepository.findTopByOrderByCreatedAtDesc()).thenReturn(Optional.of(form));
        org.mockito.Mockito.lenient().when(formRepository.findAllForUpdate()).thenReturn(List.of(form));
    }
}
