# SMASH

**조 편성, 매일 참여 투표, 출석, 회비, 택시비 정산을 한곳에서 처리하는 배드민턴 동아리 운영 앱**

![Java](https://img.shields.io/badge/Java_21-007396?style=flat-square)
![Spring Boot](https://img.shields.io/badge/Spring_Boot_3.5-6DB33F?style=flat-square&logo=springboot&logoColor=white)
![MariaDB](https://img.shields.io/badge/MariaDB-003545?style=flat-square&logo=mariadb&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter&logoColor=white)
![AWS EC2](https://img.shields.io/badge/AWS_EC2-FF9900?style=flat-square)
![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-2088FF?style=flat-square&logo=githubactions&logoColor=white)

<!-- 스크린샷 자리: 부원 홈, 부원 일정, 임원 출석 현황, 회비 회차 (가로 4장, 가짜 데이터로 찍은 것만) -->

## 프로젝트 소개

동아리 부회장으로 일하면서 조 배정, 참여 투표, 출석 계산, 회비 확인을 카카오톡과 엑셀로 했습니다. 규칙이 서로 얽혀 있어 손으로 계산하면 실수가 생겼습니다. 이 규칙을 서버가 대신 계산하도록 만든 앱입니다.

- **혼자 했습니다.** 기획, 화면과 DB 설계, 서버와 앱 개발, 배포까지 맡았습니다. 2026년 6월에 시작했습니다.
- **규모:** API 130개, 테이블 33개, 자동 테스트는 서버 1,163개와 앱 14,874개입니다.
- **현재 상태 (2026-12-31):** 서버는 AWS에 배포돼 있습니다. 앱은 TestFlight와 Google Play 내부 테스트까지 올려 본 뒤 화면을 새로 만들었고, 새 버전의 실기기 확인과 출시를 준비하고 있습니다. **정식 출시 전이라 실제 사용자는 아직 없습니다.**

알아 두면 읽기 쉬운 말 세 가지입니다.

| 말 | 뜻 |
|---|---|
| 조 | 요일과 시간대가 정해진 활동 모임. 부원은 한 조에 속합니다 |
| 보장 횟수 | 한 기간에 내 조의 활동에 나올 수 있는 횟수. 출석 현황의 분모입니다 |
| 이월 | 내 조 활동에 빠지는 대신 같은 기간의 다른 조 활동에 나가 채우는 것 |

## 해결한 문제

### 1. 알림을 다 보낼 때까지 응답이 오지 않던 문제

- **상황:** 임원이 회비 회차를 만들면 부원에게 푸시가 갑니다. 아직 사용자가 없는 단계에서 코드를 검토하다가, 부원이 많을수록 응답이 늦어지는 구조를 찾았고 로컬 실험으로 확인했습니다.
- **원인:** 요청을 처리하는 스레드가 Firebase에 한 명씩 보낸 뒤에야 응답했습니다.
- **선택:** 발송 기록을 먼저 저장하고, 커밋된 뒤 별도 스레드가 보냅니다. 기록에 유니크 제약이 있어 동시에 눌러도 한 번만 갑니다. 서버를 끌 때는 보내던 알림을 정해진 시간까지 마칩니다.
- **버린 방법:** `@EnableAsync`와 실행기 빈은 스프링 부트의 기본 실행기를 바꿔 다른 기능에 영향을 줍니다. 대기열이 찼을 때 알림을 버리는 방식도 쓰지 않고, 그 요청이 직접 보내게 했습니다.
- **결과:** 회차 만들기 응답이 **12.2초에서 0.06초**가 됐습니다. 부원 12명, 한 건 발송을 1초로 맞춘 가짜 발송기로 잰 로컬 실험 값입니다. 강제 종료로 끊긴 알림을 다시 보내지는 않습니다.

```mermaid
sequenceDiagram
    actor A as 임원
    participant S as 서버
    participant D as DB
    participant P as 발송 스레드
    participant F as Firebase
    A->>S: 회비 회차 만들기
    S->>D: 회차 저장
    S->>D: 발송 기록 저장 (유니크 제약)
    S->>P: 커밋 뒤 id만 넘김
    S-->>A: 바로 응답
    P->>D: 받을 사람을 다시 조회
    loop 부원마다
        P->>F: 푸시 발송 (실패해도 다음 사람 계속)
    end
```

코드: [PushDispatcher](backend/app/src/main/java/com/smash/api/fcm/PushDispatcher.java), [DuesPushService](backend/app/src/main/java/com/smash/api/duesround/DuesPushService.java)

### 2. 같은 날짜를 두 번 이월하지 못하게 하기

- **상황:** 하루는 한 번만 이월에 쓸 수 있습니다. 그런데 아직 활동이 만들어지지 않은 미래 날짜도 쓸 수 있어야 했습니다.
- **원인:** 기존 유니크 제약은 활동 id 기준이라 활동이 없는 날짜는 막지 못합니다. 조회로 먼저 확인해도 동시에 온 두 요청은 함께 통과할 수 있습니다.
- **선택:** 쓴 날짜를 따로 저장하고 부원과 날짜에 유니크 제약을 걸었습니다. 활동이 취소되면 다른 이월에 다시 쓸 수 있고, 복구하면 그 사이에 쓰지 않은 부원의 이월만 되살아납니다.
- **버린 방법:** 미래 활동을 미리 만들면 단순하지만, 나중에 바뀐 시간표나 자유활동 기간이 반영되지 않습니다.
- **결과:** MariaDB에 동시 요청 5종류(복구, 다른 이월, 정규 참여, 취소를 섞음)를 15번씩 보냈고, 한 날짜가 두 번 쓰인 적이 없었습니다.

```java
@UniqueConstraint(
        name = "uk_participation_user_carryover_date",
        columnNames = {"user_id", "carryover_target_date"})
```

코드: [Participation](backend/app/src/main/java/com/smash/domain/participation/Participation.java), [CarryoverConcurrencyTest](backend/app/src/test/java/com/smash/api/activity/CarryoverConcurrencyTest.java)

### 3. 요청이 겹치면 두 번 저장되거나 500이 나던 문제

- **상황:** 단추를 두 번 누르거나 임원 여럿이 함께 쓰는 상황을 실제 서버와 MariaDB로 재현했습니다. 투표와 지원서가 여러 개 저장되고, 투표 취소와 합격 처리는 500 오류가 났습니다. 임원 두 명이 동시에 서로를 부원으로 바꾸면 임원이 한 명도 남지 않았습니다.
- **원인:** 먼저 읽고 조건을 확인한 뒤 저장하는 코드라, 그 사이에 다른 요청이 끼어들 수 있었습니다. MariaDB 11.8은 읽은 뒤 바뀐 행을 고치려 하면 1020 오류를 냅니다. H2로 돌리던 테스트에서는 이 오류가 보이지 않았습니다.
- **선택:** 트랜잭션의 첫 조회에서 행을 잠가 요청을 차례로 처리합니다. 고유한 값이 없는 투표, 일정, 메모는 같은 사람이 10초 안에 다시 보낸 같은 내용을 한 번만 저장합니다. 그래도 남는 충돌은 500 대신 "다른 요청과 겹쳤어요"라고 알립니다.
- **버린 방법:** 오류가 나면 서버가 알아서 다시 시도하는 방식을 모든 곳에 쓰지 않았습니다. 알림이 두 번 가거나 결과가 달라질 수 있어서, 몇 번을 해도 결과가 같은 기기 토큰 저장과 회비 확인에만 썼습니다.
- **결과:** 고치기 전 코드에 겹침 테스트 34개를 두 번 돌리면 32개와 31개가 실패했습니다. 그 뒤 테스트를 더해 지금은 45개이고 모두 통과합니다. 사진 올리기는 아직 막지 않아서, 두 번 보내면 두 번 저장됩니다.

코드: [DbConflict](backend/app/src/main/java/com/smash/common/exception/DbConflict.java), [OverlappingRequestsTest](backend/app/src/test/java/com/smash/OverlappingRequestsTest.java)

### 4. 출석 현황의 분모가 날마다 커지던 문제

- **상황:** 활동이 다섯 번 있는 달인데, 10일에는 분모가 2이고 16일에는 3이었습니다. 남은 횟수를 알 수 없었습니다.
- **원인:** 활동은 매일 자정에 그날 것만 만들어지는데, 만들어진 활동만 셌습니다.
- **선택:** 이미 만들어진 활동과 앞으로 열릴 날의 예측을 더해 기간 단위로 셉니다. 예측은 활동을 실제로 만드는 코드와 같은 판정(`ActiveSlots`)을 씁니다.
- **버린 방법:** 처음에는 예측이 요일만 봤습니다. 같은 요일의 한 시간대만 끄면 실제와 어긋나서 요일과 시간대를 함께 보도록 고쳤습니다.
- **결과:** 날이 지나도 분모가 그대로입니다. 활동이 취소되거나 일정이 바뀔 때만 달라집니다.

코드: [GuaranteeCounter](backend/app/src/main/java/com/smash/api/guarantee/GuaranteeCounter.java), [ActiveSlots](backend/app/src/main/java/com/smash/api/activity/ActiveSlots.java)

### 5. 배포된 서버의 DB와 API를 안전하게 바꾸기

- **상황:** 서버를 먼저 배포하면 앱은 한동안 옛 버전입니다. DB 변경이 잘못되면 되돌릴 수도 있어야 합니다.
- **선택:** 새 열은 비워 둘 수 있게 더하고, **옛 서버 → SQL → 새 서버** 순서로 바꿉니다. 새 기능은 새 필드와 선택 파라미터로 더해서 옛 앱의 요청도 계속 받습니다.
- **버린 방법:** 기존 기록의 새 열을 배포 전에 채우지 않았습니다. 옛 서버는 그 열을 몰라서, 응답을 바꿔도 날짜가 계속 막히기 때문입니다.
- **결과:** 이월 날짜를 더할 때 임시 MariaDB에서 이 순서와 되돌리기를 실제 요청으로 확인했습니다. 옛 서버와 새 서버의 응답도 비교했습니다. 옛 앱을 직접 실행한 확인은 아닙니다.

### 6. 탈퇴해도 다른 부원의 기록이 깨지지 않게 하기

- **상황:** 사용자를 참조하는 테이블이 14개입니다. 행을 지우면 외래 키에 걸리고, 억지로 지우면 다른 부원의 정산과 활동 기록이 깨집니다.
- **선택:** 이름, 학번, 연락처, 비밀번호는 지우거나 알아볼 수 없는 값으로 바꿉니다. 기기 토큰, 메모, 정산 계좌, 지원서 내용도 정리합니다. 참여와 정산 기록은 익명으로 남깁니다.
- **버린 방법:** 행을 지우는 방식입니다. 활동 기록이 있는 부원은 지울 수 없었습니다.
- **결과:** 본인 탈퇴와 임원의 부원 삭제가 같은 코드를 씁니다. 같은 학번을 다시 등록할 수 있고, 마지막 임원은 탈퇴할 수 없습니다.

코드: [WithdrawalService](backend/app/src/main/java/com/smash/api/auth/WithdrawalService.java)

### 7. 앱을 켜고 첫 화면까지 4.5초 걸리던 문제

- **상황:** 자동 로그인 뒤 홈 화면이 뜨기까지 오래 걸렸습니다.
- **원인:** 단계별로 재 보니 앱 초기화는 9ms였고, 서버와 암호화 연결을 맺는 데 약 2.8초(중앙값)가 걸렸습니다. 서버를 외부에 공개하던 중계 경로가 원인이었습니다. 개발 PC는 내부망으로 연결돼 이 지연이 보이지 않았습니다.
- **선택:** 중계 경로를 없애고 Nginx와 Let's Encrypt로 직접 HTTPS를 연결했습니다.
- **결과:** 암호화 연결은 약 0.02초, 홈에 들어가기 전 로그인 확인은 **4,565ms에서 275ms**가 됐습니다. 2026년 11월에 잰 값입니다.

## 주요 기능

| 부원 | 임원 |
|---|---|
| 오늘 활동 응답: 참여, 불참, 이월, 다른 조 참여 | 활동 자동 생성, 취소와 복구, 자유활동 기간 |
| 내 일정, 보장 횟수와 이월 가능한 날 확인 | 기간별 출석 현황과 부족한 부원 확인 |
| 가능 요일 제출, 조 편성표 보기 | 자동 조 배정: 미리보기, 수정, 확정 |
| 회비 금액과 계좌 확인, 납부 알리기 | 회비 회차 만들기, 납부 확인, 미납 알림 |
| 내 호차 확인, 택시비 나누기와 토스 송금 연결 | 호차 배정 |
| 투표 참여 (익명, 기명) | 투표 만들기, 동아리 일정과 학기 관리 |
| 알림 종류별 켜고 끄기, 회원 탈퇴 | 웹 지원서 양식과 QR, 합격 처리, 엑셀 내보내기 |
| | 부원, 가입코드, 활동 사진 관리 |

## 구조

```mermaid
flowchart LR
    APP["Flutter 앱<br/>iOS, Android"] --> NGINX["Nginx<br/>HTTPS, 요청 제한"]
    WEB["웹 지원서"] --> NGINX
    subgraph EC2["AWS EC2"]
        NGINX --> API["Spring Boot API"]
        SCH["스케줄러<br/>활동 생성, 정기 알림"] --- API
        API --> DB[("MariaDB")]
        API --> FS["사진 파일"]
    end
    API --> FCM["Firebase 푸시"]
    FCM -.-> APP
    GH["GitHub Actions"] -.->|"테스트를 통과하면 배포"| API
```

핵심 테이블만 그렸습니다. 선은 논리적인 관계이고, 일부는 외래 키 없이 id로 연결합니다.

```mermaid
erDiagram
    club_groups |o--o{ users : "소속"
    club_groups ||--o{ activity : "날짜마다 하나"
    users ||--o{ participation : "응답"
    activity ||--o{ participation : "참여 기록"
    users ||--o{ member_availability : "가능 요일"
    club_groups ||--o{ member_availability : "후보 조"
    activity ||--o{ transport_group : "호차"
    transport_group ||--o{ transport_member : "탑승"
    users ||--o{ transport_member : "탑승자"
    transport_group ||--o| taxi_settlement : "정산"
    dues_round ||--o{ dues_round_payment : "납부 상태"
    users ||--o{ dues_round_payment : "부원별"
    dues_round ||--o{ dues_reminder_log : "발송 기록"
```

```text
backend/app/src/main/java/com/smash
├── api/        기능별 컨트롤러와 서비스 (activity, duesround, guarantee, transport ...)
├── domain/     엔티티와 리포지토리
├── auth/       토큰 검사, 시도 제한
├── common/     암호화, 예외 처리, 공통 응답
└── scheduler/  활동 자동 생성, 마감 알림
frontend/app/lib
├── core/       API 통신, 디자인 부품
├── features/   기능별 화면과 상태
└── dev/        서버 없이 화면을 보는 개발용 갤러리
```

## 테스트와 품질

2026-12-31에 확인했습니다.

| | 테스트 | 결과 | 주로 확인하는 것 |
|---|---|---|---|
| 서버 | 1,163개 | 모두 통과 | 운영 규칙, 동시 요청, 롤백, 권한과 오류 응답, 알림 중복과 실패 |
| 앱 | 14,874개 | 모두 통과 | 화면 상태, 큰 글자, 오류 안내, 중복 누름 방지 |

- 앱 테스트 수에는 같은 화면을 폭과 글자 크기를 바꿔 가며 반복한 검사가 약 1만 개 들어 있습니다.
- 서버 전체 기동과 겹친 요청 테스트 47개는 MariaDB로 확인합니다. DB 주소가 없으면 건너뛰지 않고 실패합니다.
- **PR과 배포:** main으로 가는 PR마다 GitHub Actions가 MariaDB 11.8을 띄워 서버 테스트를 모두 돌립니다. 서버가 바뀐 채 머지되면 같은 테스트를 다시 돌리고, 통과해야 배포합니다.
- **배포 뒤 확인:** 새 서버가 응답하는지 보고 60초를 더 지켜봅니다. 실패하면 이전 버전으로 자동으로 되돌립니다. 이 배포 스크립트도 가짜 서버로 26가지 상황을 테스트합니다. DB 변경은 자동으로 되돌리지 않습니다.
- **변이 테스트:** 규칙을 일부러 한 곳씩 틀리게 바꾸고 테스트가 잡아내는지 봅니다. 서버는 PR 6개(#19~#24)에서 112개를 모두 잡았습니다. 앱은 2026년 12월 29일부터 한 다섯 번의 작업에서 149개 중 148개를 잡았고, 남은 1개는 지금 앱에서는 결과가 달라지지 않는 변경입니다. 처음에 놓친 것은 테스트를 보강했습니다. 사용한 스크립트는 저장소에 넣지 않았습니다.

## 보안

- **비밀번호와 토큰:** 비밀번호는 BCrypt로, 갱신 토큰은 해시로만 저장합니다. 로그인과 가입은 실패가 반복되면 잠시 막습니다.
- **권한:** 임원 기능은 서버가 역할을 확인합니다. 사용자는 요청 본문이 아니라 토큰으로 구분하고, 정산은 같은 호차에 탄 사람만 볼 수 있습니다.
- **계좌번호:** 택시비 정산의 결제자 계좌번호와 조 회비 계좌번호는 AES-256-GCM으로 암호화해 저장합니다. 키가 없으면 서버가 시작되지 않습니다.
- **사진:** 파일 내용으로 이미지인지 검사하고, 임원만 볼 수 있습니다.
- **비밀 값:** 운영 설정과 키는 저장소 밖에 둡니다.

## 기술 스택

| 분류 | 기술 |
|---|---|
| 서버 | Java 21, Spring Boot 3.5, Spring Security, Spring Data JPA, JWT, Firebase Admin SDK, Apache POI |
| 앱 | Flutter, Riverpod, go_router, Dio, Firebase Messaging |
| DB와 배포 | MariaDB, AWS EC2, Nginx, Let's Encrypt, systemd, GitHub Actions |
| 테스트 | JUnit 5, Mockito, AssertJ, H2, MariaDB, flutter_test |

## 로컬 실행

**서버:** Java 21, 빈 MariaDB 데이터베이스 `smash`, 본인 Firebase 프로젝트의 서비스 계정 키가 필요합니다. 키는 `backend/app/src/main/resources/firebase-service-account.json`에 둡니다(git에서 제외됨). 테이블은 첫 실행 때 만들어집니다.

```bash
cd backend/app
export SPRING_DATASOURCE_URL=jdbc:mariadb://localhost:3306/smash
export SPRING_DATASOURCE_DRIVER_CLASS_NAME=org.mariadb.jdbc.Driver
export DB_USERNAME=smash_user DB_PASSWORD=local-pass
export JWT_SECRET=$(openssl rand -base64 48)
export APP_CRYPTO_KEY=$(openssl rand -base64 32)   # 같은 DB를 계속 쓰려면 값을 보관
export APP_UPLOAD_DIR=$HOME/smash-photos
./gradlew bootRun      # API 문서: http://localhost:8080/swagger-ui.html
```

첫 임원은 DB에 직접 넣고, API 문서의 `/auth/signup`에서 이 학번과 가입코드로 가입합니다.

```sql
INSERT INTO users (student_no, name, role, status, is_leader, created_at)
VALUES ('20260001', '홍길동', 'ADMIN', 'PENDING', 0, NOW());
INSERT INTO invite_code (code, is_active, created_at) VALUES ('LOCAL1', 1, NOW());
```

**서버 테스트:** 개발용과 다른 **빈 MariaDB 데이터베이스**가 필요합니다. 키는 테스트가 가짜로 만들어 씁니다.

```bash
cd backend/app
export SPRING_DATASOURCE_URL=jdbc:mariadb://localhost:3306/smash_test
export DB_USERNAME=smash_user DB_PASSWORD=local-pass
./gradlew test
```

**앱:** 화면 갤러리는 서버와 Firebase 설정 없이 가짜 데이터로 화면을 보여 줍니다.

```bash
cd frontend/app
flutter pub get
flutter run -t lib/dev/screen_gallery_main.dart
flutter test
```

앱 전체를 실행하려면 `flutterfire configure`로 `lib/firebase_options.dart`를 만들고, `lib/core/constants/app_constants.dart`의 `baseUrl`을 본인 서버로 바꿉니다.

**문서:** [기획서](docs/01-기획서.md), [기능 정의](docs/02-MVP기능정의.md), [ERD](docs/03-ERD.md), [핵심 로직](docs/04-핵심로직.md), [API 명세](docs/05-API명세.md), [배포와 되돌리기](docs/06-배포.md)

## AI 도구를 쓴 방식

구현과 테스트 작성에 Claude Code를 활용했습니다. 어떤 문제를 어떤 규칙으로 풀지 정하고, 결과를 검토하고, 머지와 운영 배포를 하는 일은 직접 했습니다.

## 만든 사람

김동현, [@kor-BaKi](https://github.com/kor-BaKi)
