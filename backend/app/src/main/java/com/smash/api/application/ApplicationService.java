package com.smash.api.application;

import com.smash.common.DoubleTap;
import com.smash.common.exception.GlobalExceptionHandler;
import com.smash.domain.user.DistinctNames;
import com.smash.common.exception.BusinessException;
import com.smash.domain.application.*;
import com.smash.domain.availability.MemberAvailability;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.apache.poi.ss.usermodel.*;
import org.apache.poi.xssf.usermodel.*;
import org.apache.poi.ss.usermodel.FillPatternType;
import org.apache.poi.ss.usermodel.HorizontalAlignment;
import org.apache.poi.ss.usermodel.IndexedColors;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import org.springframework.beans.factory.annotation.Autowired;
import java.time.Clock;
import java.time.LocalDateTime;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

import java.util.List;
import java.util.Optional;
import java.util.stream.Collectors;

@Service
public class ApplicationService {

    private final ApplicationFormRepository formRepository;
    private final FormQuestionRepository questionRepository;
    private final ApplicationRepository applicationRepository;
    private final ApplicationAnswerRepository answerRepository;
    private final UserRepository userRepository;
    private final MemberAvailabilityRepository availabilityRepository;
    private final GroupRepository groupRepository;
    private final ApplicationMemoRepository memoRepository;
    private final Clock clock; // 접수 기간 판정에 쓰는 시계 (테스트에서 고정 시계를 넣는다)

    /** 운영용: JVM 기본 시간대(SmashApplication에서 Asia/Seoul로 고정)의 시계를 쓴다. DB의 LocalDateTime(벽시계)과 같은 기준이다 */
    @Autowired
    public ApplicationService(
            ApplicationFormRepository formRepository,
            FormQuestionRepository questionRepository,
            ApplicationRepository applicationRepository,
            ApplicationAnswerRepository answerRepository,
            UserRepository userRepository,
            MemberAvailabilityRepository availabilityRepository,
            GroupRepository groupRepository,
            ApplicationMemoRepository memoRepository) {
        this(formRepository, questionRepository, applicationRepository, answerRepository, userRepository,
                availabilityRepository, groupRepository, memoRepository, Clock.systemDefaultZone());
    }

    /** 테스트용: 고정 시계를 넣는다 (AttemptCounter, SignupAttemptService와 같은 방식) */
    ApplicationService(
            ApplicationFormRepository formRepository,
            FormQuestionRepository questionRepository,
            ApplicationRepository applicationRepository,
            ApplicationAnswerRepository answerRepository,
            UserRepository userRepository,
            MemberAvailabilityRepository availabilityRepository,
            GroupRepository groupRepository,
            ApplicationMemoRepository memoRepository,
            Clock clock) {
        this.formRepository = formRepository;
        this.questionRepository = questionRepository;
        this.applicationRepository = applicationRepository;
        this.answerRepository = answerRepository;
        this.userRepository = userRepository;
        this.availabilityRepository = availabilityRepository;
        this.groupRepository = groupRepository;
        this.memoRepository = memoRepository;
        this.clock = clock;
    }

    // 폼 관리 (ADMIN)

    // 폼 생성
    // 폼 생성 (새 학기용): 이전 폼은 마감하고, 옵션에 따라 질문을 복사
    @Transactional
    public ApplicationFormResponse createForm(ApplicationFormRequest request) {
        validatePeriod(request.getStartDate(), request.getEndDate());

        Optional<ApplicationForm> previous = formRepository.findAllForUpdate().stream().findFirst();

        // 이전 폼 마감 (접수 중인 폼이 둘이 되는 것 방지)
        previous.ifPresent(p -> p.toggle(false));

        ApplicationForm form = formRepository.save(
                ApplicationForm.builder()
                        .isActive(false)
                        .startDate(request.getStartDate())
                        .endDate(request.getEndDate())
                        .build()
        );

        if (request.isCopyQuestions() && previous.isPresent()) {
            List<FormQuestion> oldQuestions =
                    questionRepository.findByFormOrderByOrderIndex(previous.get());
            for (FormQuestion q : oldQuestions) {
                questionRepository.save(
                        FormQuestion.builder()
                                .form(form)
                                .content(q.getContent())
                                .questionType(q.getQuestionType())
                                .isRequired(q.isRequired())
                                .orderIndex(q.getOrderIndex())
                                .options(q.getOptions())
                                .build()
                );
            }
        }

        List<FormQuestion> questions = questionRepository.findByFormOrderByOrderIndex(form);
        return ApplicationFormResponse.of(form, questions, form.availabilityAt(now()));
    }

    // 현재 폼 조회
    @Transactional(readOnly = true)
    public ApplicationFormResponse getForm() {
        ApplicationForm form = getLatestForm();
        List<FormQuestion> questions = questionRepository.findByFormOrderByOrderIndex(form);
        return ApplicationFormResponse.of(form, questions, form.availabilityAt(now()));
    }

    // 폼 활성 / 비활성 토글
    @Transactional
    public void toggleForm(boolean isActive) {
        ApplicationForm form = lockLatestForm();
        form.toggle(isActive);
    }

    // 폼 기간 수정
    @Transactional
    public void updateFormPeriod(ApplicationFormRequest request) {
        validatePeriod(request.getStartDate(), request.getEndDate());

        ApplicationForm form = lockLatestForm();
        form.updatePeriod(request.getStartDate(), request.getEndDate());
    }

    // 시작과 종료가 모두 있으면 종료가 시작보다 이후여야 한다. 하나라도 비어 있으면 검증하지 않는다.
    private void validatePeriod(LocalDateTime startDate, LocalDateTime endDate) {
        if (startDate != null && endDate != null && !endDate.isAfter(startDate)) {
            throw new BusinessException(
                    "INVALID_PERIOD", "모집 종료 시각은 시작 시각보다 이후로 설정해 주세요.");
        }
    }

    // 질문 관리 (ADMIN)

    // 질문 추가
    @Transactional
    public ApplicationFormResponse addQuestion(FormQuestionRequest request) {
        ApplicationForm form = lockLatestForm();
        List<FormQuestion> existing = questionRepository.findByFormOrderByOrderIndex(form);

        questionRepository.save(
                FormQuestion.builder()
                        .form(form)
                        .content(request.getContent())
                        .questionType(QuestionType.valueOf(request.getQuestionType()))
                        .isRequired(request.isRequired())
                        .orderIndex(existing.size()) // 맨 마지막에 추가
                        .options(request.getOptions())
                        .build()
        );

        List<FormQuestion> updated = questionRepository.findByFormOrderByOrderIndex(form);
        return ApplicationFormResponse.of(form, updated, form.availabilityAt(now()));
    }

    // 질문 삭제
    @Transactional
    public ApplicationFormResponse deleteQuestion(Long questionId) {
        formRepository.findAllForUpdate(); // 지원서 제출과 차례로 처리한다. 첫 조회여야 한다
        FormQuestion question = questionRepository.findById(questionId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 질문입니다."
                ));

        // 답변은 질문 행을 가리키는 외래 키라서, 답변이 있는 질문을 지우면 DB 오류(서버 오류 500)가 난다. 미리 명확한 오류로 거절한다.
        // 질문, 답변, 질문 순서는 바뀌지 않는다
        if (answerRepository.existsByQuestion(question)) {
            throw new BusinessException(
                    "QUESTION_HAS_ANSWERS", "이미 답변이 있는 질문은 삭제할 수 없습니다.");
        }
        questionRepository.delete(question);

        ApplicationForm form = question.getForm();
        // 순서 재정렬
        List<FormQuestion> remaining = questionRepository.findByFormOrderByOrderIndex(form);
        for (int i = 0; i < remaining.size(); i++) {
            remaining.get(i).update(
                    remaining.get(i).getContent(),
                    remaining.get(i).isRequired(),
                    i
            );
        }

        return ApplicationFormResponse.of(form, remaining, form.availabilityAt(now()));
    }

    // 질문 순서 변경
    @Transactional
    public ApplicationFormResponse reorderQuestions(List<Long> questionIds) {
        formRepository.findAllForUpdate();
        for (int i = 0; i < questionIds.size(); i++) {
            FormQuestion question = questionRepository.findById(questionIds.get(i))
                    .orElseThrow(() -> new BusinessException(
                            "RESOURCE_NOT_FOUND", "존재하지 않는 질문입니다."
                    ));
            question.update(question.getContent(), question.isRequired(), i);
        }
        ApplicationForm form = getLatestForm();
        List<FormQuestion> updated = questionRepository.findByFormOrderByOrderIndex(form);
        return ApplicationFormResponse.of(form, updated, form.availabilityAt(now()));
    }

    // 지원서 (웹 폼)

    // 현재 활성 폼 조회 (웹 폼용)
    @Transactional
    public ApplicationFormResponse getActiveForm() {
        ApplicationForm form = getLatestForm();
        requireAccepting(form);
        List<FormQuestion> questions = questionRepository.findByFormOrderByOrderIndex(form);
        return ApplicationFormResponse.of(form, questions, form.isAcceptingAt(now()));
    }

    // 지원서 제출
    @Transactional
    public void submit(ApplicationSubmitRequest request) {
        ApplicationForm form = lockLatestForm();

        requireAccepting(form);

        // 중복 지원 방지
        if (applicationRepository.existsByFormAndStudentNo(form, request.getStudentNo())) {
            throw new BusinessException("ALREADY_APPLIED", "이미 지원한 학번입니다.");
        }

        // 희망 활동 시간 저장
        String availabilities = request.getAvailabilities().stream()
                .map(a -> a.getDayOfWeek().name() + ":" + a.getTimeSlot().name())
                .collect(Collectors.joining(","));

        // 지원서 저장
        Application application = applicationRepository.save(
                Application.builder()
                        .form(form)
                        .name(request.getName())
                        .studentNo(request.getStudentNo())
                        .department(request.getDepartment())
                        .phone(request.getPhone())
                        .availabilities(availabilities)
                        .build()
        );

        // 답변 저장
        if (request.getAnswers() != null) {
            for (ApplicationSubmitRequest.AnswerRequest answerRequest : request.getAnswers()) {
                FormQuestion question = questionRepository.findById(answerRequest.getQuestionId())
                        .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 질문입니다."));
                answerRepository.save(
                        ApplicationAnswer.builder()
                                .application(application)
                                .question(question)
                                .answer(answerRequest.getAnswer())
                                .build()
                );
            }
        }
    }

    // 지원서 관리 (ADMIN)

    // 지원서 목록 조회
    @Transactional
    public List<ApplicationResponse> getApplications() {
        ApplicationForm form = getLatestForm();
        List<Application> applications = applicationRepository.findByFormOrderByCreatedAtDesc(form);
        // 이미 부원인 학번은 지원서마다 조회하지 않고 한 번에 가져온다
        Set<String> memberStudentNos = findMemberStudentNos(applications);
        return applications.stream()
                .map(a -> ApplicationResponse.ofSimple(a, memberStudentNos.contains(a.getStudentNo())))
                .toList();
    }

    // 지원서 상세 조회
    @Transactional(readOnly = true)
    public ApplicationResponse getApplication(Long applicationId) {
        Application application = getApplicationById(applicationId);
        List<ApplicationAnswer> answers =
                answerRepository.findByApplicationOrderByQuestionOrderIndex(application);
        List<ApplicationMemo> memos =
                memoRepository.findByApplicationOrderByCreatedAtAsc(application);
        boolean alreadyMember = userRepository.existsByStudentNo(application.getStudentNo());
        return ApplicationResponse.of(application, answers, memos, alreadyMember,
                DistinctNames.load(userRepository));
    }

    // 합격 처리
    @Transactional
    public void accept(Long applicationId) {
        Application application = lockApplication(applicationId);

        // 탈퇴한 지원자의 익명화된 지원서는 합격 처리하지 않는다 (가입할 수 없는 계정이 만들어진다)
        if (application.isAnonymized()) {
            throw new BusinessException(
                    "APPLICATION_ANONYMIZED", "탈퇴한 지원자의 지원서는 합격 처리할 수 없습니다.");
        }

        // 중복 확인
        if (userRepository.existsByStudentNo(application.getStudentNo())) {
            if (application.getStatus() == ApplicationStatus.ACCEPTED) {
                return; // 합격을 두 번 눌렀거나 전체 합격이 먼저 처리했다. 계정은 이미 있다
            }
            throw new BusinessException("ALREADY_EXISTS", "이미 등록된 학번입니다.");
        }

        application.accept();

        // users 테이블 자동 등록 (PENDING)
        User newUser = userRepository.save(
                User.builder()
                        .name(application.getName())
                        .studentNo(application.getStudentNo())
                        .department(application.getDepartment())
                        .phone(application.getPhone())
                        .role(Role.MEMBER)
                        .status(Status.PENDING)
                        .build()
        );

        // member_availability 자동 등록
        String[] pairs = application.getAvailabilities().split(",");
        for (String pair : pairs) {
            String[] parts = pair.split(":");
            DayOfWeek dayOfWeek = DayOfWeek.valueOf(parts[0]);
            TimeSlot timeSlot = TimeSlot.valueOf(parts[1]);

            Group group = groupRepository
                    .findByDayOfWeekAndTimeSlot(dayOfWeek, timeSlot)
                    .orElseThrow(() -> new BusinessException(
                            "RESOURCE_NOT_FOUND", "해당 조가 존재하지 않습니다."));

            availabilityRepository.save(
                    MemberAvailability.builder()
                            .user(newUser)
                            .group(group)
                            .build()
            );
        }
    }

    /** 요청이 들어왔을 때의 상태. 잠그는 트랜잭션 안에서 먼저 읽으면 MariaDB가 1020 오류를 내므로 밖에서 따로 읽는다 */
    public ApplicationStatus getStatus(Long applicationId) {
        return applicationRepository.findStatusNow(applicationId).orElse(null);
    }

    // 불합격 처리
    @Transactional
    public void reject(Long applicationId, ApplicationStatus seen) {
        Application application = lockApplication(applicationId);
        // 이 요청이 기다리는 사이에 합격 처리되어 계정이 만들어졌다. 이미 합격인 지원서를 불합격으로 바꾸는 것(옛 앱에 있다)은 받는다
        if (application.getStatus() == ApplicationStatus.ACCEPTED && seen == ApplicationStatus.PENDING) {
            throw overlapped();
        }
        application.reject();
    }

    // 메모 수정
    @Transactional
    public void updateMemo(Long applicationId, String memo) {
        Application application = lockApplication(applicationId);
        application.updateMemo(memo);
    }

    private static BusinessException overlapped() {
        return new BusinessException(GlobalExceptionHandler.CONCURRENT_REQUEST,
                GlobalExceptionHandler.CONCURRENT_REQUEST_MESSAGE);
    }

    // 지원서를 바꾸는 요청의 첫 조회. 오래된 지원서 삭제와도 차례로 처리된다
    private Application lockApplication(Long applicationId) {
        return applicationRepository.findByIdForUpdate(applicationId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 지원서입니다."
                ));
    }

    private Application getApplicationById(Long applicationId) {
        return applicationRepository.findById(applicationId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 지원서입니다."
                ));
    }

    private LocalDateTime now() {
        return LocalDateTime.now(clock);
    }

    /**
     * 지금 접수를 받을 수 있는 양식인지 확인한다 (지원서 제출과 웹 폼 조회가 같은 판정을 쓴다).
     * 오류 코드는 기존 FORM_NOT_ACTIVE 하나로 두고(apply.html과 앱이 이 코드와 문구를 그대로 보인다), 문구로 이유를 구분한다
     */
    private void requireAccepting(ApplicationForm form) {
        switch (form.availabilityAt(now())) {
            case OPEN -> { }
            case NOT_STARTED -> throw new BusinessException("FORM_NOT_ACTIVE", "아직 지원 기간이 아닙니다.");
            case ENDED -> throw new BusinessException("FORM_NOT_ACTIVE", "지원 기간이 종료되었습니다.");
            case INACTIVE -> throw new BusinessException("FORM_NOT_ACTIVE", "현재 지원 기간이 아닙니다.");
        }
    }

    // 양식과 질문을 바꾸거나 지원서를 내는 요청의 첫 조회. 겹친 요청이 차례로 처리된다
    private ApplicationForm lockLatestForm() {
        return formRepository.findAllForUpdate().stream().findFirst()
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "지원 폼이 존재하지 않습니다."
                ));
    }

    private ApplicationForm getLatestForm() {
        return formRepository.findTopByOrderByCreatedAtDesc()
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "지원 폼이 존재하지 않습니다."
                ));
    }

    // 메모 추가
    @Transactional
    public void addMemo(Long applicationId, String content, User admin) {
        Application application = lockApplication(applicationId);
        if (memoRepository.existsByApplicationAndAdminAndContentAndCreatedAtAfter(
                application, admin, content, DoubleTap.since())) {
            return; // 단추를 두 번 눌렀다
        }
        memoRepository.save(
                ApplicationMemo.builder()
                        .application(application)
                        .admin(admin)
                        .content(content)
                        .build()
        );
    }

    // 메모 삭제
    @Transactional
    public void deleteMemo(Long memoId) {
        memoRepository.deleteById(memoId);
    }

    // 전체 합격 처리: 처리 대기 지원서를 합격 처리하고 부원 계정을 만든다.
    // 이미 부원인 지원서(같은 학번의 계정이 있음)는 상태를 바꾸지 않고 건너뛴다
    @Transactional
    public AcceptAllResponse acceptAll() {
        ApplicationForm form = lockLatestForm();
        // 잠그고 읽어서 전체 합격이 동시에 두 번 돌아도 같은 지원서를 두 번 처리하지 않는다
        List<Application> pendingApplications = applicationRepository
                .findByFormAndStatusForUpdate(form, ApplicationStatus.PENDING);

        Set<String> memberStudentNos = findMemberStudentNos(pendingApplications);

        int accepted = 0;
        List<Long> skippedIds = new java.util.ArrayList<>();
        int skippedAnonymized = 0;

        for (Application application : pendingApplications) {
            // 탈퇴한 지원자의 익명화된 지원서는 건너뛴다 (상태는 그대로 처리 대기)
            if (application.isAnonymized()) {
                skippedIds.add(application.getId());
                skippedAnonymized++;
                continue;
            }
            if (memberStudentNos.contains(application.getStudentNo())) {
                skippedIds.add(application.getId());
                continue;
            }
            application.accept();
            registerUser(application);
            memberStudentNos.add(application.getStudentNo());
            accepted++;
        }

        return AcceptAllResponse.builder()
                .accepted(accepted)
                .skipped(skippedIds.size())
                .skippedAlreadyMember(skippedIds.size() - skippedAnonymized)
                .skippedAnonymized(skippedAnonymized)
                .skippedApplicationIds(skippedIds)
                .build();
    }

    // 지원서들의 학번 중 이미 users에 있는 것 (쿼리 한 번)
    private Set<String> findMemberStudentNos(List<Application> applications) {
        if (applications.isEmpty()) return new HashSet<>();
        List<String> studentNos = applications.stream()
                .map(Application::getStudentNo)
                .distinct()
                .toList();
        return new HashSet<>(userRepository.findExistingStudentNos(studentNos));
    }

    @Transactional
    public void cancelReject(Long applicationId) {
        Application application = lockApplication(applicationId);
        // 불합격 취소는 불합격인 지원서에만 있는 단추다. 합격이면 그 사이에 다른 임원이 합격 처리했다
        if (application.getStatus() == ApplicationStatus.ACCEPTED) {
            throw overlapped();
        }
        application.cancelReject();
    }

    // 엑셀 내보내기
    public byte[] exportToExcel() {
        ApplicationForm form = getLatestForm();
        List<Application> applications =
                applicationRepository.findByFormOrderByCreatedAtDesc(form);
        List<FormQuestion> questions =
                questionRepository.findByFormOrderByOrderIndex(form);

        try (XSSFWorkbook workbook = new XSSFWorkbook()) {
            XSSFSheet sheet = workbook.createSheet("지원서 목록");

            // 헤더 스타일
            XSSFCellStyle headerStyle = workbook.createCellStyle();
            headerStyle.setFillForegroundColor(new XSSFColor(new byte[]{(byte)61, (byte)123, (byte)245}, null));
            headerStyle.setFillPattern(FillPatternType.SOLID_FOREGROUND);
            XSSFFont headerFont = workbook.createFont();
            headerFont.setColor(IndexedColors.WHITE.getIndex());
            headerFont.setBold(true);
            headerStyle.setFont(headerFont);
            headerStyle.setAlignment(HorizontalAlignment.CENTER);

            // 헤더 행 생성
            Row headerRow = sheet.createRow(0);
            int col = 0;
            String[] fixedHeaders = {"이름", "학번", "학과", "전화번호"};
            for (String header : fixedHeaders) {
                Cell cell = headerRow.createCell(col++);
                cell.setCellValue(header);
                cell.setCellStyle(headerStyle);
            }
            // 커스텀 질문 헤더
            for (FormQuestion q : questions) {
                Cell cell = headerRow.createCell(col++);
                cell.setCellValue(q.getContent());
                cell.setCellStyle(headerStyle);
            }

            // 희망 활동 시간 헤더
            Cell timeCell = headerRow.createCell(col++);
            timeCell.setCellValue("희망 활동 시간");
            timeCell.setCellStyle(headerStyle);

            // 데이터 행 생성
            int rowNum = 1;
            for (Application app : applications) {
                Row row = sheet.createRow(rowNum++);
                int c = 0;

                row.createCell(c++).setCellValue(app.getName());
                row.createCell(c++).setCellValue(app.getStudentNo());
                row.createCell(c++).setCellValue(app.getDepartment());
                row.createCell(c++).setCellValue(app.getPhone());

                // 커스텀 질문 답변
                List<ApplicationAnswer> answers =
                        answerRepository.findByApplicationOrderByQuestionOrderIndex(app);
                Map<Long, String> answerMap = answers.stream()
                        .collect(Collectors.toMap(
                                a -> a.getQuestion().getId(),
                                ApplicationAnswer::getAnswer
                        ));
                for (FormQuestion q : questions) {
                    row.createCell(c++).setCellValue(
                            answerMap.getOrDefault(q.getId(), ""));
                }

                row.createCell(c++).setCellValue(
                        formatAvailabilities(app.getAvailabilities()));
            }

            // 열 너비 자동 조정
            for (int i = 0; i < col; i++) {
                sheet.autoSizeColumn(i);
            }

            ByteArrayOutputStream out = new ByteArrayOutputStream();
            workbook.write(out);
            return out.toByteArray();

        } catch (IOException e) {
            throw new BusinessException("SERVER_ERROR", "엑셀 파일 생성에 실패했습니다.");
        }
    }

    private String formatAvailabilities(String availabilities) {
        if (availabilities == null) return "";
        Map<String, String> dayMap = Map.of(
                "MON", "월", "TUE", "화", "WED", "수",
                "THU", "목", "FRI", "금"
        );
        Map<String, String> slotMap = Map.of(
                "SLOT_13_15", "1-3시",
                "SLOT_15_17", "3-5시"
        );
        return Arrays.stream(availabilities.split(","))
                .map(pair -> {
                    String[] parts = pair.split(":");
                    return dayMap.getOrDefault(parts[0], parts[0]) + " "
                            + slotMap.getOrDefault(parts[1], parts[1]);
                })
                .collect(Collectors.joining(", "));
    }

    private void registerUser(Application application) {
        User newUser = userRepository.save(
                User.builder()
                        .name(application.getName())
                        .studentNo(application.getStudentNo())
                        .department(application.getDepartment())
                        .phone(application.getPhone())
                        .role(Role.MEMBER)
                        .status(Status.PENDING)
                        .build()
        );
        String[] pairs = application.getAvailabilities().split(",");
        for (String pair : pairs) {
            String[] parts = pair.split(":");
            DayOfWeek dayOfWeek = DayOfWeek.valueOf(parts[0]);
            TimeSlot timeSlot = TimeSlot.valueOf(parts[1]);
            Group group = groupRepository
                    .findByDayOfWeekAndTimeSlot(dayOfWeek, timeSlot)
                    .orElseThrow(() -> new BusinessException(
                            "RESOURCE_NOT_FOUND", "해당 조가 존재하지 않습니다."));
            availabilityRepository.save(
                    MemberAvailability.builder()
                            .user(newUser)
                            .group(group)
                            .build()
            );
        }
    }
}
