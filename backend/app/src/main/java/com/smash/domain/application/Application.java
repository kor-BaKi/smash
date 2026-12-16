package com.smash.domain.application;

import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

@Entity
@Table(name = "application")
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class Application { // 지원서

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "form_id", nullable = false)
    private ApplicationForm form; // 어떤 폼으로 지원했는지 연결

    @Column(nullable = false)
    private String name;

    @Column(nullable = false)
    private String studentNo;

    @Column(nullable = false)
    private String department;

    @Column(nullable = false)
    private String phone;

    @Column(nullable = false)
    private String availabilities; // "MON:SLOT_13_15,THU:SLOT_15_17"

    @Column(nullable = false)
    @Enumerated(EnumType.STRING)
    private ApplicationStatus status; // 지원서 상태 : 미처리, 합격, 불합격

    @Column
    private String memo; // 메모 : ex. "면접 잘 봄.", "대회 급수 지역 A조" 등

    @Column(nullable = false, updatable = false)
    private LocalDateTime createdAt;

    @PrePersist
    protected void onCreate() { // 지원서가 처음 저장될 때 자동으로 실행
        this.createdAt = LocalDateTime.now(); // 현재 시각 자동 저장
        this.status = ApplicationStatus.PENDING; // PENDING으로 초기화
    }

    public void cancelReject() { this.status = ApplicationStatus.PENDING; }

    @Builder
    public Application(ApplicationForm form, String name, String studentNo, String department, String phone, String availabilities) {
        this.form = form;
        this.name = name;
        this.studentNo = studentNo;
        this.department = department;
        this.phone = phone;
        this.availabilities = availabilities;
    }

    public void accept() { this.status = ApplicationStatus.ACCEPTED; }
    public void reject() { this.status = ApplicationStatus.REJECTED; }

    /** 탈퇴로 개인정보가 지워진 지원서인가. 합격 처리하면 쓸모없는 가입 전 계정이 만들어지므로 합격 대상이 아니다 */
    public boolean isAnonymized() {
        return studentNo != null && studentNo.startsWith(ANONYMIZED_STUDENT_NO_PREFIX);
    }
    public void updateMemo(String memo) { this.memo = memo; } // 메모 수정

    /** 익명화된 지원서의 학번 앞부분 (실제 학번은 이렇게 시작하지 않는다). 익명화 여부는 이 학번으로 판별한다 */
    public static final String ANONYMIZED_STUDENT_NO_PREFIX = "withdraw-app-";
    public static final String ANONYMIZED_NAME = "탈퇴한 지원자";

    // 지원자 탈퇴 시 개인정보 지움 (필수 컬럼이라 대체 값 넣음)
    public void anonymize() {
        this.name = ANONYMIZED_NAME;
        this.studentNo = ANONYMIZED_STUDENT_NO_PREFIX + this.id;
        this.department = "-";
        this.phone = "-";
        this.memo = null;
    }
}
