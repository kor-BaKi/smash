package com.smash.api.application;

import com.smash.domain.user.DistinctNames;
import com.smash.domain.application.Application;
import com.smash.domain.application.ApplicationAnswer;
import com.smash.domain.application.ApplicationMemo;
import lombok.Builder;
import lombok.Getter;

import java.time.LocalDateTime;
import java.util.List;

@Getter
@Builder
public class ApplicationResponse {
    private Long id;
    private String name;
    private String studentNo;
    private String department;
    private String phone;
    private String availabilities;
    private String status;
    private String memo;
    private LocalDateTime createdAt;
    private List<AnswerResponse> answers;
    private List<MemoResponse> memos;

    /** 같은 학번의 계정(users)이 이미 있는가 (이미 부원). 목록과 상세에 있는 추가 필드이다 */
    private boolean alreadyMember;

    @Builder
    @Getter
    public static class AnswerResponse {
        private Long questionId;
        private String questionContent;
        private String answer;
    }

    // 상세 조회용 (답변 포함)
    // 상세 조회용 (답변 + 메모 포함)
    public static ApplicationResponse of(
            Application application,
            List<ApplicationAnswer> answers,
            List<ApplicationMemo> memos,
            boolean alreadyMember,
            DistinctNames names) {
        return ApplicationResponse.builder()
                .id(application.getId())
                .name(application.getName())
                .studentNo(application.getStudentNo())
                .department(application.getDepartment())
                .phone(application.getPhone())
                .availabilities(application.getAvailabilities())
                .status(application.getStatus().name())
                .memo(application.getMemo())
                .createdAt(application.getCreatedAt())
                .answers(answers.stream()
                        .map(a -> AnswerResponse.builder()
                                .questionId(a.getQuestion().getId())
                                .questionContent(a.getQuestion().getContent())
                                .answer(a.getAnswer())
                                .build())
                        .toList())
                .memos(memos.stream()
                        .map(memo -> MemoResponse.of(memo, names))
                        .toList())
                .alreadyMember(alreadyMember)
                .build();
    }

    // 목록 조회용 (답변 X)
    public static ApplicationResponse ofSimple(Application application, boolean alreadyMember) {
        return ApplicationResponse.builder()
                .id(application.getId())
                .name(application.getName())
                .studentNo(application.getStudentNo())
                .department(application.getDepartment())
                .phone(application.getPhone())
                .availabilities(application.getAvailabilities())
                .status(application.getStatus().name())
                .memo(application.getMemo())
                .createdAt(application.getCreatedAt())
                .alreadyMember(alreadyMember)
                .build();
    }

    @Getter
    @Builder
    public static class MemoResponse {
        private Long id;
        private String adminName;
        private String adminDistinctName; // 같은 이름이 있을 때만 (없으면 null)
        private String content;
        private String createdAt;

        public static MemoResponse of(ApplicationMemo memo, DistinctNames names) {
            return MemoResponse.builder()
                    .id(memo.getId())
                    .adminName(memo.getAdmin().getName())
                    .adminDistinctName(names.of(memo.getAdmin()))
                    .content(memo.getContent())
                    .createdAt(memo.getCreatedAt().toString().substring(0, 16))
                    .build();
        }
    }

    /*

        목록 화면: 이름, 학번, 학과, 상태만 보임
           → 답변까지 다 가져오면 데이터가 너무 많음
           → ofSimple() 사용

        상세 화면: 모든 답변 내용까지 보임
           → of() 사용

     */

}
