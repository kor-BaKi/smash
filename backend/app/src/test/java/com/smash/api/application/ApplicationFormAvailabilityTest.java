package com.smash.api.application;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import com.smash.domain.application.ApplicationAnswerRepository;
import com.smash.domain.application.ApplicationForm;
import com.smash.domain.application.ApplicationForm.Availability;
import com.smash.domain.application.ApplicationFormRepository;
import com.smash.domain.application.ApplicationMemoRepository;
import com.smash.domain.application.ApplicationRepository;
import com.smash.domain.application.FormQuestionRepository;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;

import java.time.Clock;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;

/**
 * 임원용 양식 응답의 availability(OPEN / INACTIVE / NOT_STARTED / ENDED): 값과 경계 시각, accepting과의 일관성, JSON 필드.
 * 지원자용 공개 응답에는 availability가 없다
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class ApplicationFormAvailabilityTest {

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

    final ObjectMapper mapper = new ObjectMapper().registerModule(new JavaTimeModule());

    ApplicationService serviceAt(LocalDateTime now) {
        Clock clock = Clock.fixed(now.toInstant(ZoneOffset.UTC), ZoneId.of("UTC"));
        return new ApplicationService(formRepository, questionRepository, applicationRepository,
                answerRepository, userRepository, availabilityRepository, groupRepository,
                memoRepository, clock);
    }

    static ApplicationForm form(boolean active, LocalDateTime start, LocalDateTime end) {
        return ApplicationForm.builder().isActive(active).startDate(start).endDate(end).build();
    }

    JsonNode adminJson(ApplicationForm f, LocalDateTime now) throws Exception {
        latestForm(f);
        given(questionRepository.findByFormOrderByOrderIndex(any())).willReturn(List.of());
        return mapper.valueToTree(serviceAt(now).getForm());
    }

    // ---------------------------------------------------------------- 네 가지 상태 (응답 JSON)

    @Test
    @DisplayName("OPEN: 켜져 있고 기간 안")
    void open() throws Exception {
        JsonNode j = adminJson(form(true, START, END), START.plusDays(1));
        assertThat(j.get("availability").asText()).isEqualTo("OPEN");
        assertThat(j.get("accepting").asBoolean()).isTrue();
        assertThat(j.get("isActive").asBoolean()).isTrue();
    }

    @Test
    @DisplayName("INACTIVE: 꺼져 있으면 기간이 있어도 INACTIVE (기간 안, 시작 전, 마감 후 모두)")
    void inactive_winsOverPeriod() throws Exception {
        for (LocalDateTime now : List.of(START.plusDays(1), START.minusDays(1), END.plusDays(1))) {
            JsonNode j = adminJson(form(false, START, END), now);
            assertThat(j.get("availability").asText()).as(now.toString()).isEqualTo("INACTIVE");
            assertThat(j.get("accepting").asBoolean()).isFalse();
            assertThat(j.get("isActive").asBoolean()).isFalse();
        }
    }

    @Test
    @DisplayName("NOT_STARTED: 켜져 있고 시작 전")
    void notStarted() throws Exception {
        JsonNode j = adminJson(form(true, START, END), START.minusSeconds(1));
        assertThat(j.get("availability").asText()).isEqualTo("NOT_STARTED");
        assertThat(j.get("accepting").asBoolean()).isFalse();
        assertThat(j.get("isActive").asBoolean()).isTrue();
    }

    @Test
    @DisplayName("ENDED: 켜져 있고 마감이 지남")
    void ended() throws Exception {
        JsonNode j = adminJson(form(true, START, END), END.plusHours(1));
        assertThat(j.get("availability").asText()).isEqualTo("ENDED");
        assertThat(j.get("accepting").asBoolean()).isFalse();
        assertThat(j.get("isActive").asBoolean()).isTrue();
    }

    @Test
    @DisplayName("기간이 없고 켜져 있으면 OPEN, 꺼져 있으면 INACTIVE")
    void noPeriod() throws Exception {
        assertThat(adminJson(form(true, null, null), END.plusYears(5)).get("availability").asText())
                .isEqualTo("OPEN");
        assertThat(adminJson(form(false, null, null), END).get("availability").asText())
                .isEqualTo("INACTIVE");
    }

    // ---------------------------------------------------------------- 경계 시각

    @Test
    @DisplayName("정확히 시작 시각이면 OPEN, 1초 전이면 NOT_STARTED")
    void startBoundary() throws Exception {
        ApplicationForm f = form(true, START, END);
        assertThat(adminJson(f, START).get("availability").asText()).isEqualTo("OPEN");
        assertThat(adminJson(f, START.minusSeconds(1)).get("availability").asText()).isEqualTo("NOT_STARTED");
    }

    @Test
    @DisplayName("마감 1초 전은 OPEN, 정확히 마감 시각은 ENDED")
    void endBoundary() throws Exception {
        ApplicationForm f = form(true, START, END);
        assertThat(adminJson(f, END.minusSeconds(1)).get("availability").asText()).isEqualTo("OPEN");
        assertThat(adminJson(f, END).get("availability").asText()).isEqualTo("ENDED");
        assertThat(adminJson(f, END.plusSeconds(1)).get("availability").asText()).isEqualTo("ENDED");
    }

    // ---------------------------------------------------------------- accepting과의 일관성

    @Test
    @DisplayName("모든 조합에서 accepting == (availability == OPEN)이고 isAcceptingAt과도 같다")
    void acceptingConsistentWithAvailability() throws Exception {
        List<LocalDateTime> times = List.of(START.minusDays(1), START.minusSeconds(1), START,
                START.plusSeconds(1), END.minusSeconds(1), END, END.plusSeconds(1), END.plusDays(1));
        List<LocalDateTime> starts = java.util.Arrays.asList(null, START);
        List<LocalDateTime> ends = java.util.Arrays.asList(null, END);
        for (boolean active : new boolean[]{true, false}) {
            for (LocalDateTime s : starts) {
                for (LocalDateTime e : ends) {
                    for (LocalDateTime now : times) {
                        ApplicationForm f = form(active, s, e);
                        JsonNode j = adminJson(f, now);
                        boolean open = "OPEN".equals(j.get("availability").asText());
                        String ctx = active + " " + s + " " + e + " " + now;
                        assertThat(j.get("accepting").asBoolean()).as(ctx).isEqualTo(open);
                        assertThat(open).as(ctx).isEqualTo(f.isAcceptingAt(now));
                        assertThat(j.get("availability").asText()).as(ctx)
                                .isEqualTo(f.availabilityAt(now).name());
                    }
                }
            }
        }
    }

    @Test
    @DisplayName("availability는 네 가지 값 이름이 그대로 나간다")
    void valueNames() {
        assertThat(Availability.values()).extracting(Enum::name)
                .containsExactly("OPEN", "INACTIVE", "NOT_STARTED", "ENDED");
    }

    // ---------------------------------------------------------------- JSON 모양

    @Test
    @DisplayName("임원용 응답 JSON에 availability와 accepting과 기존 필드가 모두 있다")
    void adminJsonFields() throws Exception {
        JsonNode j = adminJson(form(true, START, END), START.plusDays(1));
        for (String name : List.of("id", "isActive", "startDate", "endDate", "questions", "accepting", "availability")) {
            assertThat(j.has(name)).as(name).isTrue();
        }
    }

    @Test
    @DisplayName("지원자용 공개 응답(getActiveForm)에는 availability가 없고 기존처럼 accepting이 있다")
    void publicResponseUnchanged() throws Exception {
        latestForm(form(true, START, END));
        given(questionRepository.findByFormOrderByOrderIndex(any())).willReturn(List.of());
        JsonNode j = mapper.valueToTree(serviceAt(START.plusDays(1)).getActiveForm());
        assertThat(j.has("availability")).isFalse();
        assertThat(j.get("accepting").asBoolean()).isTrue();
        assertThat(j.has("isActive")).isTrue();
    }

    @Test
    @DisplayName("질문 추가 응답(임원용)에도 availability가 같은 값으로 들어간다")
    void addQuestionResponseHasAvailability() throws Exception {
        ApplicationForm f = form(true, START, END);
        latestForm(f);
        given(questionRepository.findByFormOrderByOrderIndex(any())).willReturn(List.of());
        FormQuestionRequest req = new FormQuestionRequest();
        org.springframework.test.util.ReflectionTestUtils.setField(req, "content", "질문");
        org.springframework.test.util.ReflectionTestUtils.setField(req, "questionType", "TEXT");
        JsonNode j = mapper.valueToTree(serviceAt(END).addQuestion(req));
        assertThat(j.get("availability").asText()).isEqualTo("ENDED");
        assertThat(j.get("accepting").asBoolean()).isFalse();
    }

    /** 가장 최근 양식. 읽는 요청과 쓰는 요청(잠금)이 다른 조회를 쓴다 */
    private void latestForm(ApplicationForm form) {
        org.mockito.Mockito.lenient().when(formRepository.findTopByOrderByCreatedAtDesc()).thenReturn(Optional.of(form));
        org.mockito.Mockito.lenient().when(formRepository.findAllForUpdate()).thenReturn(List.of(form));
    }
}
