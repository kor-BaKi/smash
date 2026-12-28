package com.smash.domain.user;

import jakarta.persistence.*;
import lombok.AccessLevel;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Entity
@Table(name = "users")
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class User {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false, unique = true) // NOT NULL, 중복 불가
    private String studentNo;

    @Column(nullable = false)
    private String name;

    // 구분 이름 (1~10자, 없으면 null). 이름이 같은 활동 중 부원을 구분하려고 임원이 정한다. 로그에 남기지 않는다
    @Column(length = 10)
    private String distinctName;

    private String password;

    private String department;

    private String phone;

    private String joinTerm;

    private Long groupId; // 추가

    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    private Role role;

    @Column(nullable = false)
    private boolean isLeader = false;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    private Status status;

    private LocalDateTime deletedAt;

    @Column(nullable = false, updatable = false)
    private LocalDateTime createdAt;

    @PrePersist // DB에 처음 저장되기 직전에 자동으로 실행. createdAt을 현재 시각으로 채워주는 용도
    protected void onCreate() {
        this.createdAt = LocalDateTime.now();
    }

    @Builder
    public User(String studentNo, String name, String password,
                String department, String phone, String joinTerm,
                Role role, Status status) {
        this.studentNo = studentNo;
        this.name = name;
        this.password = password;
        this.department = department;
        this.phone = phone;
        this.joinTerm = joinTerm;
        this.role = role;
        this.status = status;
    }

    public void signup(String encodedPassword) {
        this.password = encodedPassword;
        this.status = Status.ACTIVE;
    }

    public void assignGroup(Long groupId) {
        this.groupId = groupId;
    }

    public void reject() {
        this.status = Status.REJECTED;
    }

    public void restorePending() {
        this.status = Status.PENDING;
    }

    public void changePassword(String encodedPassword) {
        this.password = encodedPassword;
    }

    public void changeRole(Role role) {
        this.role = role;
    }

    public void changeDistinctName(String distinctName) {
        this.distinctName = distinctName;
    }

    public void updateInfo(String department, String phone) {
        if (department != null) this.department = department;
        if (phone != null) this.phone = phone;
    }

    // 탈퇴용 메서드
    public void withdraw() {
        this.studentNo = "withdrawn-" + this.id; // 학번은 유니크라서 id로 치환
        this.name = "탈퇴한 회원";
        this.distinctName = null;
        this.password = null;
        this.department = null;
        this.phone = null;
        this.joinTerm = null;
        this.groupId = null;
        this.role = Role.MEMBER;
        this.isLeader = false;
        this.deletedAt = LocalDateTime.now();
    }
}