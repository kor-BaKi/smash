package com.smash;

import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.test.system.CapturedOutput;
import org.junit.jupiter.api.extension.ExtendWith;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.google.firebase.FirebaseApp;
import com.smash.api.application.ExpiredApplicationCleaner;
import com.smash.auth.JwtProvider;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.function.IntFunction;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * 같은 때에 들어온 요청을 실제 서버와 MariaDB로 확인한다. H2에서는 1020(읽은 뒤 바뀐 행)과 교착이 똑같이 나지 않는다.
 * 우연히 통과하지 않도록 같은 상황을 여러 번([ROUNDS]) 되풀이하고, 매번 저장된 결과까지 본다.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {"spring.datasource.driver-class-name=org.mariadb.jdbc.Driver",
                // SmashApplication.main이 정하는 값과 같다
                SmashApplication.HIBERNATE_ERROR_LOG + "=OFF", SmashApplication.DRIVER_ERROR_LOG + "=OFF"})
@DirtiesContext
@ExtendWith(OutputCaptureExtension.class)
class OverlappingRequestsTest {

    private static final int ROUNDS = Integer.getInteger("overlap.rounds", 12);
    private static final ObjectMapper JSON = new ObjectMapper();

    record Request(long userId, String role, String method, String path, String body, String session) {
        Request(long userId, String role, String method, String path, String body) {
            this(userId, role, method, path, body, null);
        }
    }

    record Reply(int status, JsonNode body) {
        String code() {
            return body.path("error").path("code").asText("");
        }

        /** "200" 또는 "409 ALREADY_EXISTS" */
        String summary() {
            return status == 200 ? "200" : status + " " + code();
        }
    }

    @LocalServerPort private int port;
    @Autowired private JdbcTemplate db;
    @Autowired private JwtProvider jwt;
    @Autowired private PasswordEncoder encoder;
    @Autowired private PlatformTransactionManager transactionManager;
    @Autowired private ExpiredApplicationCleaner cleaner;

    private final HttpClient http = HttpClient.newHttpClient();
    private long admin;
    private long me;
    private long other;
    private long monGroup;
    private long tueGroup;
    private long monActivity;
    private long tueActivity;

    @DynamicPropertySource
    static void testSettings(DynamicPropertyRegistry registry) {
        SmashApplicationTests.testSettings(registry);
    }

    @AfterAll
    static void closeFirebase() {
        FirebaseApp.getApps().forEach(FirebaseApp::delete);
    }

    @BeforeEach
    void setUp() {
        wipe();
        admin = user("overlap-admin", "ADMIN", null);
        monGroup = insert("INSERT INTO club_groups(day_of_week,time_slot) VALUES('MON','SLOT_13_15')");
        tueGroup = insert("INSERT INTO club_groups(day_of_week,time_slot) VALUES('TUE','SLOT_13_15')");
        me = user("overlap-me", "MEMBER", monGroup);
        other = user("overlap-other", "MEMBER", monGroup);
        monActivity = activity(monGroup, "2099-06-08");
        tueActivity = activity(tueGroup, "2099-06-09");
    }

    // ---------------------------------------------------------------- 활동 응답

    @Test
    @DisplayName("활동 응답: 같은 응답과 다른 응답이 겹쳐도 모두 성공하고 하나만 남는다")
    void participation() {
        String path = "/api/v1/me/activities/" + monActivity + "/participation";
        repeat(() -> db.update("DELETE FROM participation"),
                i -> member(me, "POST", path, i % 2 == 0 ? "{\"type\":\"REGULAR\"}" : "{\"type\":\"ABSENT\"}"),
                4, List.of("200"),
                () -> assertThat(count("participation")).isEqualTo(1));
    }

    @Test
    @DisplayName("응답 취소: 두 번 눌러도 모두 성공한다")
    void cancelParticipation() {
        String path = "/api/v1/me/activities/" + monActivity + "/participation";
        repeat(() -> {
                    db.update("DELETE FROM participation");
                    db.update("INSERT INTO participation(activity_id,user_id,type,created_at) VALUES(?,?,'REGULAR',NOW())",
                            monActivity, me);
                },
                i -> member(me, "DELETE", path, null), 3, List.of("200"),
                () -> assertThat(count("participation")).isZero());
    }

    @Test
    @DisplayName("이월: 한 날짜를 두 활동에서 겹쳐 써도 한 번만 쓰인다")
    void carryover() {
        long wedGroup = insert("INSERT INTO club_groups(day_of_week,time_slot) VALUES('WED','SLOT_13_15')");
        long wedActivity = activity(wedGroup, "2099-06-10");
        String body = "{\"type\":\"CARRYOVER\",\"targetActivityId\":" + monActivity + "}";
        repeat(() -> db.update("DELETE FROM participation"),
                i -> member(me, "POST", "/api/v1/me/activities/" + (i % 2 == 0 ? tueActivity : wedActivity)
                        + "/participation", body),
                4, List.of("200", "400 INVALID_CARRYOVER_TARGET"),
                () -> assertThat(count("participation")).isEqualTo(1));
    }

    // ---------------------------------------------------------------- 투표

    private final long[] poll = new long[3]; // 투표, 선택지 둘

    private void newPoll() {
        db.update("DELETE FROM poll_votes");
        db.update("DELETE FROM poll_options");
        db.update("DELETE FROM polls");
        poll[0] = insert("INSERT INTO polls(title,is_anonymous,is_closed,created_by,created_at) VALUES('t',0,0,?,NOW())", admin);
        poll[1] = insert("INSERT INTO poll_options(poll_id,content,order_index) VALUES(?,'a',0)", poll[0]);
        poll[2] = insert("INSERT INTO poll_options(poll_id,content,order_index) VALUES(?,'b',1)", poll[0]);
    }

    @Test
    @DisplayName("투표: 같은 선택지를 겹쳐 눌러도 모두 성공하고 한 표만 남는다")
    void voteSame() {
        repeat(this::newPoll,
                i -> member(me, "POST", "/api/v1/polls/" + poll[0] + "/vote", "{\"optionId\":" + poll[1] + "}"),
                4, List.of("200"), () -> assertThat(count("poll_votes")).isEqualTo(1));
    }

    @Test
    @DisplayName("투표: 다른 선택지가 겹치면 한 표만 남는다")
    void voteDifferent() {
        repeat(this::newPoll,
                i -> member(me, "POST", "/api/v1/polls/" + poll[0] + "/vote", "{\"optionId\":" + poll[1 + i % 2] + "}"),
                4, List.of("200", "400 ALREADY_VOTED"), () -> assertThat(count("poll_votes")).isEqualTo(1));
    }

    @Test
    @DisplayName("다시 투표하기: 투표 취소가 겹쳐도 모두 성공한다")
    void cancelVote() {
        repeat(() -> {
                    newPoll();
                    db.update("INSERT INTO poll_votes(poll_id,option_id,user_id,created_at) VALUES(?,?,?,NOW())",
                            poll[0], poll[1], me);
                },
                i -> member(me, "DELETE", "/api/v1/polls/" + poll[0] + "/vote", null), 3, List.of("200"),
                () -> assertThat(count("poll_votes")).isZero());
    }

    @Test
    @DisplayName("투표 만들기를 두 번 눌러도 투표와 알림은 하나다")
    void createPoll() {
        repeat(this::newPoll,
                i -> admin("POST", "/api/v1/admin/polls",
                        "{\"title\":\"새 투표\",\"options\":[\"a\",\"b\"],\"anonymous\":false,\"sendNotification\":false}"),
                3, List.of("200"),
                () -> assertThat(db.queryForObject("SELECT COUNT(*) FROM polls WHERE title='새 투표'", Integer.class))
                        .isEqualTo(1));
    }

    @Test
    @DisplayName("투표 종료를 두 번 눌러도 모두 성공한다")
    void closePoll() {
        repeat(this::newPoll, i -> admin("PATCH", "/api/v1/admin/polls/" + poll[0] + "/close", null),
                3, List.of("200"),
                () -> assertThat(db.queryForObject("SELECT is_closed FROM polls", Boolean.class)).isTrue());
    }

    // ---------------------------------------------------------------- 회비

    @Test
    @DisplayName("회비: 1차, 2차, 임원 체크가 겹쳐도 모두 성공하고 송금 완료로 남는다")
    void dues() {
        long round = insert("INSERT INTO dues_round(name,start_date,end_date,due_date,pay_start_date,base_fee,"
                + "per_session_fee,created_at) VALUES('r','2020-01-01','2099-12-31','2099-12-31','2020-01-01',1,1,NOW())");
        db.update("INSERT INTO dues_round_amount(round_id,day_of_week,session_count,amount) VALUES(?,'MON',1,2)", round);
        repeat(() -> db.update("DELETE FROM dues_round_payment"),
                i -> switch (i % 3) {
                    case 0 -> member(me, "POST", "/api/v1/me/dues/rounds/" + round + "/opened", null);
                    case 1 -> member(me, "POST", "/api/v1/me/dues/rounds/" + round + "/confirm", null);
                    default -> admin("PUT", "/api/v1/admin/dues/rounds/" + round + "/members/" + me + "/payment",
                            "{\"checked\":true}");
                },
                6, List.of("200"),
                () -> assertThat(db.queryForList("SELECT level FROM dues_round_payment", String.class))
                        .containsExactly("CONFIRMED"));
    }

    @Test
    @DisplayName("조 회비 계좌: 처음 등록이 겹쳐도 하나만 남고 은행과 번호가 섞이지 않는다")
    void groupAccount() {
        repeat(() -> db.update("DELETE FROM group_account"),
                i -> admin("PUT", "/api/v1/admin/dues/accounts/" + monGroup,
                        "{\"bankName\":\"은행" + i + "\",\"accountNumber\":\"1111-222" + i + "\",\"accountHolder\":\"예금주" + i + "\"}"),
                4, List.of("200"),
                () -> {
                    Map<String, Object> row = db.queryForMap("SELECT bank_name b, account_holder h FROM group_account");
                    assertThat(row.get("b").toString().substring(2)).isEqualTo(row.get("h").toString().substring(3));
                });
    }

    @Test
    @DisplayName("학기: 등록을 두 번 눌러도 겹치는 학기가 두 개 생기지 않는다")
    void semesterIsNotDuplicated() {
        db.update("INSERT INTO semester(start_date,end_date,created_at) VALUES('2020-01-01','2020-01-31',NOW())");
        repeat(() -> db.update("DELETE FROM semester WHERE start_date > '2098-01-01'"),
                i -> admin("POST", "/api/v1/admin/semesters", "{\"startDate\":\"2099-03-02\",\"endDate\":\"2099-06-20\"}"),
                3, List.of("200", "409 OVERLAPPING_PERIOD"),
                () -> assertThat(count("semester")).isEqualTo(2));
    }

    @Test
    @DisplayName("회비 회차: 등록을 두 번 눌러도 회차와 시작 알림은 하나다")
    void duesRoundIsNotDuplicated() {
        db.update("INSERT INTO dues_round(name,start_date,end_date,due_date,pay_start_date,base_fee,per_session_fee,"
                + "created_at) VALUES('old','2020-01-01','2020-01-31','2020-01-31','2020-01-01',1,1,NOW())");
        db.update("INSERT INTO activity_schedule(day_of_week,time_slot,is_active) VALUES('MON','SLOT_13_15',1)");
        repeat(() -> {
                    db.update("DELETE FROM dues_reminder_log");
                    db.update("DELETE FROM dues_round_amount");
                    db.update("DELETE FROM dues_round WHERE name = 'new'");
                },
                i -> admin("POST", "/api/v1/admin/dues/rounds", "{\"name\":\"new\",\"startDate\":\"2099-03-02\","
                        + "\"endDate\":\"2099-03-31\",\"dueDate\":\"2099-03-31\"}"),
                3, List.of("200", "409 OVERLAPPING_PERIOD"),
                () -> {
                    assertThat(count("dues_round")).isEqualTo(2);
                    assertThat(count("dues_reminder_log")).isEqualTo(1);
                });
    }

    // ---------------------------------------------------------------- 호차와 택시비

    private long settlement;

    private void newSettlement() {
        clearTransport();
        long car = insert("INSERT INTO transport_group(activity_id,group_number,created_at) VALUES(?,1,NOW())", monActivity);
        db.update("INSERT INTO transport_member(transport_group_id,user_id) VALUES(?,?),(?,?)", car, me, car, other);
        settlement = insert("INSERT INTO taxi_settlement(transport_group_id,activity_id,payer_id,total_amount,"
                + "amount_per_person,created_at) VALUES(?,?,?,2000,1000,NOW())", car, monActivity, me);
        db.update("INSERT INTO taxi_settlement_payment(settlement_id,user_id,is_paid) VALUES(?,?,0)", settlement, other);
    }

    private void clearTransport() {
        for (String table : List.of("taxi_settlement_payment", "taxi_settlement", "transport_member", "transport_group")) {
            db.update("DELETE FROM " + table);
        }
    }

    @Test
    @DisplayName("택시비 송금 확인(옛 방식, 뒤집기): 겹쳐 누르면 모두 성공하고 한 번만 바뀐다")
    void settlementPayment() {
        Map<String, Integer> seen = new TreeMap<>();
        for (int round = 0; round < ROUNDS; round++) {
            newSettlement();
            Request toggle = member(me, "PATCH", "/api/v1/settlements/" + settlement + "/payments/" + other, null);
            // 두 요청이 모두 "아직 안 보냄"을 읽은 뒤에 바꾸게 한다: 읽는 동안 행을 잡고 있다가 놓는다
            try (ExecutorService pool = Executors.newFixedThreadPool(2)) {
                List<Future<Reply>> replies = new TransactionTemplate(transactionManager).execute(tx -> {
                    db.queryForList("SELECT id FROM taxi_settlement_payment FOR UPDATE");
                    List<Future<Reply>> sent = List.of(pool.submit(() -> send(toggle)), pool.submit(() -> send(toggle)));
                    sleep(250);
                    return sent;
                });
                for (Future<Reply> f : replies) seen.merge(f.get().summary(), 1, Integer::sum);
            } catch (Exception e) {
                throw new IllegalStateException(e);
            }
            assertThat(db.queryForObject("SELECT is_paid AND paid_at IS NOT NULL FROM taxi_settlement_payment",
                    Boolean.class)).isTrue();
        }
        System.out.println("[겹침] 송금 확인 " + seen);
        assertThat(seen.keySet()).containsOnly("200");
    }

    private Request pay(long requester, String body) {
        return member(requester, "PATCH", "/api/v1/settlements/" + settlement + "/payments/" + other, body);
    }

    private Map<String, Object> payment() {
        return db.queryForMap("SELECT is_paid, paid_at FROM taxi_settlement_payment");
    }

    private void assertPaid(boolean paid) {
        assertThat(payment().get("is_paid")).isEqualTo(paid);
        assertThat(payment().get("paid_at") != null).isEqualTo(paid);
    }

    @Test
    @DisplayName("택시비 송금 확인(값): 다시 보내도 되돌아가지 않고 송금한 시각도 처음 그대로다")
    void settlementPaymentByValue() throws Exception {
        newSettlement();
        assertThat(send(pay(me, "{\"paid\":false}")).summary()).isEqualTo("200"); // 이미 안 보냄
        assertPaid(false);

        Reply first = send(pay(me, "{\"paid\":true}"));
        assertThat(first.summary()).isEqualTo("200");
        assertThat(first.body().path("data").isNull()).isTrue(); // 응답 모양은 옛 방식과 같다
        assertPaid(true);
        db.update("UPDATE taxi_settlement_payment SET paid_at = '2026-01-02 03:04:05'");
        Map<String, Object> before = payment();
        assertThat(send(pay(me, "{\"paid\":true}")).summary()).isEqualTo("200");
        assertThat(payment()).isEqualTo(before);

        assertThat(send(pay(me, "{\"paid\":false}")).summary()).isEqualTo("200");
        assertPaid(false);
    }

    @Test
    @DisplayName("택시비 송금 확인(옛 방식): 본문이 없으면 부를 때마다 뒤집힌다")
    void settlementPaymentToggle() throws Exception {
        newSettlement();
        assertThat(send(pay(me, null)).summary()).isEqualTo("200");
        assertPaid(true);
        assertThat(send(pay(me, null)).summary()).isEqualTo("200");
        assertPaid(false);
    }

    @Test
    @DisplayName("택시비 송금 확인: 결제자가 아니면 403, 본문에 값이 없거나 잘못되면 400이고 아무것도 바뀌지 않는다")
    void settlementPaymentRejected() throws Exception {
        newSettlement();
        assertThat(send(pay(other, "{\"paid\":true}")).summary()).isEqualTo("403 FORBIDDEN");
        assertThat(send(pay(other, null)).summary()).isEqualTo("403 FORBIDDEN");
        for (String body : List.of("{}", "{\"paid\":null}", "{\"paid\":\"yes\"}", "{")) {
            assertThat(send(pay(me, body)).summary()).as(body).isEqualTo("400 INVALID_INPUT");
        }
        assertPaid(false);
    }

    @Test
    @DisplayName("택시비 송금 확인: 같은 값, 다른 값, 옛 방식이 겹쳐도 모두 성공하고 값과 시각이 어긋나지 않는다")
    void settlementPaymentOverlaps() {
        repeat(this::newSettlement, i -> pay(me, "{\"paid\":true}"), 4, List.of("200"), () -> assertPaid(true));
        repeat(this::newSettlement, i -> pay(me, "{\"paid\":" + (i % 2 == 0) + "}"), 4, List.of("200"),
                () -> assertPaid((Boolean) payment().get("is_paid")));
        repeat(this::newSettlement, i -> pay(me, i % 2 == 0 ? "{\"paid\":true}" : null), 4, List.of("200"),
                () -> assertPaid((Boolean) payment().get("is_paid")));
    }

    private static void sleep(long millis) {
        try {
            Thread.sleep(millis);
        } catch (InterruptedException e) {
            throw new IllegalStateException(e);
        }
    }

    @Test
    @DisplayName("택시비 정산 삭제가 겹치면 한 번 지워지고 나머지는 없다고 알린다")
    void deleteSettlement() {
        repeat(this::newSettlement, i -> member(me, "DELETE", "/api/v1/settlements/" + settlement, null),
                3, List.of("200", "404 RESOURCE_NOT_FOUND"),
                () -> assertThat(count("taxi_settlement") + count("taxi_settlement_payment")).isZero());
    }

    @Test
    @DisplayName("호차 저장: 겹쳐도 한쪽 배정이 온전히 남고 섞이지 않는다 (처음 저장과 다시 저장)")
    void assignCars() {
        String path = "/api/v1/admin/activities/" + monActivity + "/transport-groups";
        String together = "{\"groups\":[{\"memberIds\":[" + me + "," + other + "]}]}";
        String apart = "{\"groups\":[{\"memberIds\":[" + me + "]},{\"memberIds\":[" + other + "]}]}";
        int[] round = {0};
        repeat(() -> {
                    clearTransport();
                    if (round[0]++ % 2 == 1) {
                        long car = insert("INSERT INTO transport_group(activity_id,group_number,created_at) VALUES(?,1,NOW())", monActivity);
                        db.update("INSERT INTO transport_member(transport_group_id,user_id) VALUES(?,?)", car, me);
                    }
                },
                i -> admin("POST", path, i % 2 == 0 ? together : apart), 4, List.of("200"),
                () -> {
                    assertThat(count("transport_member")).isEqualTo(2);
                    assertThat(db.queryForList("SELECT group_number FROM transport_group ORDER BY 1", Integer.class))
                            .isIn(List.of(1), List.of(1, 2));
                });
    }

    // ---------------------------------------------------------------- 로그인과 기기 토큰

    private String loginBody() {
        return "{\"studentNo\":\"overlap-me\",\"password\":\"overlap-pass1\"}";
    }

    private void readyToLogin() {
        db.update("UPDATE users SET password = ? WHERE id = ?", encoder.encode("overlap-pass1"), me);
        db.update("DELETE FROM refresh_token");
    }

    @Test
    @DisplayName("로그인: 처음 로그인과 다시 로그인이 겹쳐도 모두 성공한다")
    void login() {
        readyToLogin();
        int[] round = {0};
        repeat(() -> {
                    if (round[0]++ % 2 == 0) db.update("DELETE FROM refresh_token");
                },
                i -> new Request(0, null, "POST", "/api/v1/auth/login", loginBody()), 3, List.of("200"),
                () -> assertThat(count("refresh_token")).isEqualTo(1));
    }

    @Test
    @DisplayName("로그인 유지 정보 갱신: 겹쳐도 로그아웃되지 않고, 어느 응답의 토큰을 저장해도 다음 갱신이 된다")
    void refresh() throws Exception {
        readyToLogin();
        String token = send(new Request(0, null, "POST", "/api/v1/auth/login", loginBody()))
                .body().path("data").path("refreshToken").asText();
        for (int round = 0; round < 6; round++) {
            Thread.sleep(1100); // 토큰의 발급 시각은 초 단위라서, 1초가 지나야 새 토큰이 이전 것과 다르다
            String current = token;
            List<Reply> replies = together(i -> refreshWith(current), 3);
            assertThat(replies).extracting(Reply::summary).containsOnly("200");
            List<String> issued = replies.stream()
                    .map(r -> r.body().path("data").path("refreshToken").asText()).distinct().toList();
            assertThat(issued).as("겹친 요청은 모두 같은 새 토큰을 받는다").hasSize(1);
            assertThat(issued.getFirst()).isNotEqualTo(current);
            token = issued.getFirst();
        }
        // 로그아웃한 뒤에는 방금 쓴 토큰도 통하지 않는다
        assertThat(send(member(me, "POST", "/api/v1/auth/logout", null)).status()).isEqualTo(200);
        assertThat(send(refreshWith(token)).summary()).isEqualTo("401 INVALID_REFRESH_TOKEN");
    }

    private static Request refreshWith(String token) {
        return new Request(0, null, "POST", "/api/v1/auth/refresh", "{\"refreshToken\":\"" + token + "\"}");
    }

    @Test
    @DisplayName("기기 토큰 저장: 같은 사람과 다른 사람이 겹쳐도 모두 성공하고 한 줄만 남는다")
    void saveDeviceToken() {
        repeat(() -> {
                    db.update("DELETE FROM fcm_token");
                    db.update("DELETE FROM user_notification_setting");
                },
                i -> member(i % 4 == 3 ? other : me, "POST", "/api/v1/fcm/token",
                        "{\"token\":\"overlap-device\",\"deviceType\":\"IOS\"}"),
                4, List.of("200"),
                () -> assertThat(count("fcm_token")).isEqualTo(1));
    }

    // ---------------------------------------------------------------- 새 기기에서 로그인

    private static final String WRONG_LOGIN = "{\"studentNo\":\"overlap-me\",\"password\":\"wrong-pass1\"}";

    private Request loginRequest() {
        return new Request(0, null, "POST", "/api/v1/auth/login", loginBody());
    }

    /** 앱이 받은 액세스 토큰을 그대로 써서 기기 토큰을 등록한다 */
    private String register(String accessToken, String device) throws Exception {
        HttpResponse<String> r = http.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/api/v1/fcm/token"))
                .header("Content-Type", "application/json").header("Authorization", "Bearer " + accessToken)
                .POST(HttpRequest.BodyPublishers.ofString("{\"token\":\"" + device + "\",\"deviceType\":\"IOS\"}"))
                .build(), HttpResponse.BodyHandlers.ofString());
        return new Reply(r.statusCode(), JSON.readTree(r.body())).summary();
    }

    private void device(long owner, String token) {
        db.update("INSERT INTO fcm_token(user_id,token,device_type,created_at) VALUES(?,?,'IOS',NOW())", owner, token);
    }

    private List<String> devices() {
        return db.queryForList("SELECT token FROM fcm_token ORDER BY token", String.class);
    }

    private static String issued(Reply reply, String name) {
        assertThat(reply.summary()).isEqualTo("200");
        return reply.body().path("data").path(name).asText();
    }

    @Test
    @DisplayName("로그인에 성공하면 내 기기 토큰만 모두 지운다. 실패한 로그인, 로그인 유지 갱신, 비밀번호 변경은 지우지 않는다")
    void loginClearsDevices() throws Exception {
        readyToLogin();
        device(me, "old-1");
        device(me, "old-2");
        device(other, "other-1");

        assertThat(send(new Request(0, null, "POST", "/api/v1/auth/login", WRONG_LOGIN)).summary())
                .isEqualTo("400 INVALID_PASSWORD");
        db.update("UPDATE users SET status = 'PENDING' WHERE id = ?", me);
        assertThat(send(loginRequest()).summary()).isEqualTo("403 NOT_ACTIVE");
        db.update("UPDATE users SET status = 'ACTIVE' WHERE id = ?", me);
        assertThat(devices()).containsExactly("old-1", "old-2", "other-1");

        Reply login = send(loginRequest());
        assertThat(devices()).containsExactly("other-1");

        assertThat(register(issued(login, "accessToken"), "new-1")).isEqualTo("200");
        issued(send(refreshWith(issued(login, "refreshToken"))), "accessToken");
        assertThat(send(member(me, "PATCH", "/api/v1/auth/password",
                "{\"currentPassword\":\"overlap-pass1\",\"newPassword\":\"overlap-pass2\"}")).summary()).isEqualTo("200");
        assertThat(devices()).containsExactly("new-1", "other-1");
    }

    @Test
    @DisplayName("옛 기기는 남은 액세스 토큰으로 기기 토큰을 다시 등록할 수 없고, 지금 기기는 갱신한 뒤에도 등록한다")
    void oldLoginCannotRegister() throws Exception {
        readyToLogin();
        String oldPhone = issued(send(loginRequest()), "accessToken");
        assertThat(register(oldPhone, "old")).isEqualTo("200");
        Thread.sleep(1100); // 토큰의 발급 시각은 초 단위다
        Reply login = send(loginRequest());
        String newPhone = issued(login, "accessToken");

        assertThat(register(oldPhone, "old")).isEqualTo("401 UNAUTHORIZED");
        assertThat(register(newPhone, "new")).isEqualTo("200");
        assertThat(devices()).containsExactly("new");

        // 갱신하면 전의 액세스 토큰은 401이고 (앱이 갱신해서 다시 보낸다), 새 액세스 토큰은 된다
        Thread.sleep(1100);
        String refreshed = issued(send(refreshWith(issued(login, "refreshToken"))), "accessToken");
        assertThat(register(newPhone, "new")).isEqualTo("401 UNAUTHORIZED");
        assertThat(register(refreshed, "new-rotated")).isEqualTo("200");

        // 이 확인이 생기기 전에 발급한 액세스 토큰은 만료될 때까지 받는다
        assertThat(register(jwt.generateAccessToken(me, "MEMBER", null), "before-deploy")).isEqualTo("200");

        assertThat(send(member(me, "POST", "/api/v1/auth/logout", null)).status()).isEqualTo(200);
        assertThat(register(refreshed, "after-logout")).isEqualTo("401 UNAUTHORIZED");
    }

    @Test
    @DisplayName("새 기기의 로그인과 옛 기기의 토큰 등록이 겹치면, 순서와 관계없이 옛 기기의 토큰은 남지 않는다")
    void loginWhileOldDeviceRegisters() {
        readyToLogin();
        String session = "0123456789abcdef";
        repeat(() -> {
                    db.update("DELETE FROM fcm_token");
                    db.update("DELETE FROM refresh_token");
                    db.update("INSERT INTO refresh_token(user_id,token,expires_at,create_at) "
                            + "VALUES(?,?,'2099-01-01','2020-01-01')", me, session.repeat(4));
                    device(me, "old-0");
                },
                i -> i == 0 ? loginRequest() : new Request(me, "MEMBER", "POST", "/api/v1/fcm/token",
                        "{\"token\":\"old-" + i + "\",\"deviceType\":\"IOS\"}", session),
                4, List.of("200", "401 UNAUTHORIZED"),
                () -> assertThat(devices()).isEmpty());
    }

    @Test
    @DisplayName("지금 로그인한 기기가 토큰을 등록하면 내 다른 토큰은 지운다. 로그인 표시가 없는 요청과 다른 계정의 토큰은 그대로다")
    void registerClearsOtherDevices() throws Exception {
        readyToLogin();
        String phone = issued(send(loginRequest()), "accessToken");
        assertThat(register(phone, "before-change")).isEqualTo("200");
        assertThat(register(phone, "after-change")).isEqualTo("200");
        assertThat(devices()).as("같은 기기의 토큰이 바뀌면 옛 토큰은 남지 않는다").containsExactly("after-change");

        for (int i = 0; i < 20; i++) {
            device(me, "piled-" + i);
        }
        device(other, "other-1");
        assertThat(register(jwt.generateAccessToken(me, "MEMBER", null), "no-session")).isEqualTo("200");
        assertThat(devices()).as("로그인 표시가 없으면 저장만 한다").hasSize(23);

        assertThat(register(phone, "after-change")).isEqualTo("200");
        assertThat(devices()).as("이미 등록된 토큰을 다시 등록해도 정리된다").containsExactly("after-change", "other-1");
    }

    @Test
    @DisplayName("토큰 등록이 도중에 실패하면 다른 토큰도 지워지지 않는다")
    void failedRegisterKeepsDevices() throws Exception {
        readyToLogin();
        String phone = issued(send(loginRequest()), "accessToken");
        device(me, "old-1");
        db.update("DELETE FROM user_notification_setting");
        // 토큰을 저장하고 지운 뒤의 마지막 단계(알림 설정 만들기)가 실패하게 한다
        db.execute("ALTER TABLE user_notification_setting ADD COLUMN broken INT NOT NULL");
        try {
            assertThat(register(phone, "new-1")).isNotEqualTo("200");
        } finally {
            db.execute("ALTER TABLE user_notification_setting DROP COLUMN broken");
        }
        assertThat(devices()).containsExactly("old-1");

        assertThat(register(phone, "new-1")).isEqualTo("200");
        assertThat(devices()).containsExactly("new-1");
    }

    @Test
    @DisplayName("지금 기기의 등록이 서로 겹치거나 다른 계정의 등록과 겹쳐도 모두 성공하고 계정마다 한 줄만 남는다")
    void registerTogether() {
        String session = "0123456789abcdef";
        repeat(() -> {
                    db.update("DELETE FROM fcm_token");
                    db.update("DELETE FROM refresh_token");
                    for (long id : new long[]{me, other}) {
                        db.update("INSERT INTO refresh_token(user_id,token,expires_at,create_at) VALUES(?,?,'2099-01-01','2020-01-01')",
                                id, session + String.format("%048d", id));
                        device(id, "old-" + id);
                    }
                },
                i -> new Request(i % 2 == 0 ? me : other, "MEMBER", "POST", "/api/v1/fcm/token",
                        "{\"token\":\"new-" + i + "\",\"deviceType\":\"IOS\"}", session),
                4, List.of("200"),
                () -> assertThat(db.queryForList("SELECT COUNT(*) FROM fcm_token WHERE token LIKE 'new-%' GROUP BY user_id",
                        Integer.class)).containsExactly(1, 1));
    }

    // ---------------------------------------------------------------- 지원서

    private long application;

    private void newApplication() {
        db.update("DELETE a FROM member_availability a JOIN users u ON u.id = a.user_id WHERE u.student_no LIKE 'overlap-new%'");
        db.update("DELETE FROM application_memo");
        db.update("DELETE FROM application");
        db.update("DELETE FROM users WHERE student_no LIKE 'overlap-new%'");
        db.update("DELETE FROM application_form");
        long form = insert("INSERT INTO application_form(is_active,created_at) VALUES(1,NOW())");
        application = insert("INSERT INTO application(form_id,name,student_no,department,phone,availabilities,status,"
                + "created_at) VALUES(?,'a','overlap-new','c','d','MON:SLOT_13_15','PENDING',NOW())", form);
        insert("INSERT INTO application(form_id,name,student_no,department,phone,availabilities,status,"
                + "created_at) VALUES(?,'b','overlap-new2','c','d','MON:SLOT_13_15','PENDING',NOW())", form);
    }

    private void assertAcceptedOnce() {
        assertThat(db.queryForObject("SELECT status FROM application WHERE id = ?", String.class, application))
                .isEqualTo("ACCEPTED");
        assertThat(db.queryForObject("SELECT COUNT(*) FROM users WHERE student_no = 'overlap-new'", Integer.class))
                .isEqualTo(1);
        assertThat(db.queryForObject("SELECT COUNT(*) FROM member_availability a JOIN users u ON u.id = a.user_id "
                + "WHERE u.student_no = 'overlap-new'", Integer.class)).isEqualTo(1);
    }

    @Test
    @DisplayName("합격: 여러 번 눌러도 모두 성공하고 계정은 하나다")
    void accept() {
        repeat(this::newApplication,
                i -> admin("PATCH", "/api/v1/admin/applications/" + application + "/accept", null),
                3, List.of("200"), this::assertAcceptedOnce);
    }

    @Test
    @DisplayName("전체 합격: 겹쳐도, 개별 합격과 겹쳐도 모두 성공하고 계정은 하나다")
    void acceptAll() {
        repeat(this::newApplication,
                i -> admin("PATCH", i % 3 == 2 ? "/api/v1/admin/applications/" + application + "/accept"
                        : "/api/v1/admin/applications/accept-all", null),
                3, List.of("200"), this::assertAcceptedOnce);
    }

    @Test
    @DisplayName("합격과 불합격이 겹쳐도 상태와 계정이 어긋나지 않는다")
    void acceptAndReject() {
        repeat(this::newApplication,
                i -> admin("PATCH", "/api/v1/admin/applications/" + application + (i % 2 == 0 ? "/accept" : "/reject"), null),
                2, List.of("200", "409 CONCURRENT_REQUEST"), this::assertAcceptedOnce);
    }

    @Test
    @DisplayName("오래된 지원서 삭제와 합격 처리가 겹치면, 합격해서 지원서가 남거나 지워져서 계정이 없다")
    void cleanupAndAccept() throws Exception {
        Map<String, Integer> seen = new TreeMap<>();
        for (int round = 0; round < ROUNDS; round++) {
            newApplication();
            db.update("UPDATE application SET created_at = '2020-01-01'");
            Request accept = admin("PATCH", "/api/v1/admin/applications/" + application + "/accept", null);
            int delay = round % 6;
            try (ExecutorService pool = Executors.newFixedThreadPool(2)) {
                Future<Reply> reply = pool.submit(() -> send(accept));
                Future<?> cleaning = pool.submit(() -> {
                    sleep(delay);
                    cleaner.runDaily();
                });
                cleaning.get();
                seen.merge(reply.get().summary(), 1, Integer::sum);
                boolean accepted = reply.get().status() == 200;
                assertThat(db.queryForObject("SELECT COUNT(*) FROM application WHERE id = ?", Integer.class, application))
                        .isEqualTo(accepted ? 1 : 0);
                assertThat(db.queryForObject("SELECT COUNT(*) FROM users WHERE student_no = 'overlap-new'", Integer.class))
                        .isEqualTo(accepted ? 1 : 0);
            }
        }
        System.out.println("[겹침] 오래된 지원서 삭제와 합격 " + seen);
        assertThat(seen.keySet()).isSubsetOf("200", "404 RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("지원서 제출이 겹쳐도 한 장만 저장된다")
    void submit() {
        repeat(this::newApplication,
                i -> new Request(0, null, "POST", "/api/v1/applications", "{\"name\":\"a\",\"studentNo\":\"overlap-sub\","
                        + "\"department\":\"c\",\"phone\":\"010-0000-0000\",\"availabilities\":"
                        + "[{\"dayOfWeek\":\"MON\",\"timeSlot\":\"SLOT_13_15\"}],\"answers\":[]}"),
                3, List.of("200", "400 ALREADY_APPLIED"),
                () -> assertThat(db.queryForObject("SELECT COUNT(*) FROM application WHERE student_no='overlap-sub'",
                        Integer.class)).isEqualTo(1));
    }

    // ---------------------------------------------------------------- 임원의 부원과 조 관리

    @Test
    @DisplayName("가능 요일: 제출이 겹쳐도 한 번 낸 만큼만 남는다")
    void availability() {
        db.update("UPDATE users SET group_id = NULL WHERE id = ?", me);
        repeat(() -> db.update("DELETE FROM member_availability"),
                i -> member(me, "PUT", "/api/v1/me/availability", "{\"groupIds\":[" + monGroup + "," + tueGroup + "]}"),
                3, List.of("200"), () -> assertThat(count("member_availability")).isEqualTo(2));
    }

    @Test
    @DisplayName("활동 규칙: 처음 저장이 겹쳐도 같은 요일과 시간대가 두 줄 생기지 않는다")
    void scheduleRules() {
        repeat(() -> db.update("DELETE FROM activity_schedule"),
                i -> admin("PUT", "/api/v1/admin/activity-schedules",
                        "{\"schedules\":[{\"dayOfWeek\":\"MON\",\"timeSlot\":\"SLOT_13_15\",\"isActive\":true}]}"),
                3, List.of("200", "409 CONCURRENT_REQUEST"),
                () -> assertThat(count("activity_schedule")).isEqualTo(1));
    }

    @Test
    @DisplayName("임원 두 명이 서로를 부원으로 바꿔도 임원은 한 명 이상 남는다")
    void lastAdmin() {
        long second = user("overlap-admin2", "ADMIN", null);
        repeat(() -> db.update("UPDATE users SET role = 'ADMIN' WHERE id IN (?, ?)", admin, second),
                i -> admin("PATCH", "/api/v1/admin/members/" + (i == 0 ? admin : second) + "/role?role=MEMBER", null),
                2, List.of("200", "400 LAST_ADMIN"),
                () -> assertThat(db.queryForObject("SELECT COUNT(*) FROM users WHERE role='ADMIN'", Integer.class))
                        .isEqualTo(1));
    }

    private void resetGroup() {
        db.update("UPDATE users SET group_id = ? WHERE id = ?", monGroup, me);
    }

    @Test
    @DisplayName("조 바꾸기와 조 비우기: 두 번 눌러도 모두 성공한다")
    void changeGroup() {
        String path = "/api/v1/admin/members/" + me + "/group";
        repeat(this::resetGroup, i -> admin("PATCH", path, "{\"groupId\":" + tueGroup + "}"), 3, List.of("200"),
                () -> assertThat(groupOf(me)).isEqualTo(tueGroup));
        repeat(this::resetGroup, i -> admin("DELETE", path, null), 3, List.of("200"),
                () -> assertThat(groupOf(me)).isNull());
    }

    private Long groupOf(long userId) {
        return db.queryForObject("SELECT group_id FROM users WHERE id = ?", Long.class, userId);
    }

    @Test
    @DisplayName("조장 지정: 두 번 눌러도 모두 성공한다")
    void leader() {
        repeat(() -> db.update("UPDATE club_groups SET leader_user_id = NULL"),
                i -> admin("PATCH", "/api/v1/admin/groups/" + monGroup + "/leader", "{\"leaderUserId\":" + admin + "}"),
                3, List.of("200"), () -> { });
    }

    @Test
    @DisplayName("부원 정보 수정: 다른 값이 겹치면 한쪽의 학과와 전화번호가 온전히 남는다")
    void memberInfo() {
        repeat(() -> db.update("UPDATE users SET department = '-', phone = '-' WHERE id = ?", me),
                i -> admin("PATCH", "/api/v1/admin/members/" + me + "/info",
                        "{\"department\":\"과" + i + "\",\"phone\":\"010-0000-000" + i + "\"}"),
                3, List.of("200"),
                () -> {
                    Map<String, Object> row = db.queryForMap("SELECT department d, phone p FROM users WHERE id = ?", me);
                    assertThat(row.get("p").toString()).endsWith(row.get("d").toString().substring(1));
                });
    }

    @Test
    @DisplayName("부원 삭제가 겹치면 한 번 지워지고 나머지는 없다고 알린다")
    void deleteMember() {
        int[] round = {0};
        long[] target = {0};
        repeat(() -> target[0] = user("overlap-del" + round[0]++, "MEMBER", null),
                i -> admin("DELETE", "/api/v1/admin/members/" + target[0], null),
                3, List.of("200", "404 RESOURCE_NOT_FOUND"), () -> { });
    }

    @Test
    @DisplayName("부원 등록: 같은 학번이 겹치면 한 명만 등록되고, 중복 오류가 나도 학번이 로그에 남지 않는다")
    void registerMember(CapturedOutput output) {
        repeat(() -> db.update("DELETE FROM users WHERE student_no = 'overlap-new'"),
                i -> admin("POST", "/api/v1/admin/members", "{\"studentNo\":\"overlap-new\",\"name\":\"n\","
                        + "\"department\":\"d\",\"phone\":\"010-0000-0000\",\"joinTerm\":\"2026-1\"}"),
                4, List.of("200", "409 ALREADY_REGISTERED", "409 CONCURRENT_REQUEST"),
                () -> assertThat(db.queryForObject("SELECT COUNT(*) FROM users WHERE student_no = 'overlap-new'",
                        Integer.class)).isEqualTo(1));
        assertThat(output.getAll()).doesNotContain("overlap-new");
    }

    @Test
    @DisplayName("부원 메모: 두 번 눌러도 한 번만 저장되고, 지우기도 모두 성공한다")
    void notes() {
        repeat(() -> db.update("DELETE FROM member_note"),
                i -> admin("POST", "/api/v1/admin/members/" + me + "/notes", "{\"content\":\"같은 메모\"}"),
                3, List.of("200"), () -> assertThat(count("member_note")).isEqualTo(1));
        long[] id = {0};
        repeat(() -> id[0] = insert("INSERT INTO member_note(member_id,admin_id,content,created_at) VALUES(?,?,'x',NOW())",
                        me, admin),
                i -> admin("DELETE", "/api/v1/admin/members/notes/" + id[0], null), 3, List.of("200"), () -> { });
    }

    @Test
    @DisplayName("지원서 메모: 두 번 눌러도 한 번만 저장된다")
    void applicationMemos() {
        repeat(this::newApplication,
                i -> admin("POST", "/api/v1/admin/applications/" + application + "/memos", "{\"content\":\"같은 메모\"}"),
                3, List.of("200"), () -> assertThat(count("application_memo")).isEqualTo(1));
    }

    @Test
    @DisplayName("일정: 두 번 눌러도 한 번만 저장된다")
    void calendarEvent() {
        repeat(() -> db.update("DELETE FROM schedule"),
                i -> admin("POST", "/api/v1/admin/calendar", "{\"title\":\"회의\",\"date\":\"2099-01-01\"}"),
                3, List.of("200"), () -> assertThat(count("schedule")).isEqualTo(1));
    }

    @Test
    @DisplayName("알림 설정: 처음 저장이 겹쳐도 모두 성공한다")
    void notificationSetting() {
        repeat(() -> db.update("DELETE FROM user_notification_setting"),
                i -> member(me, "PUT", "/api/v1/notification/setting", "{\"pollNotification\":false,"
                        + "\"settlementNotification\":true,\"activityNotification\":true}"),
                3, List.of("200"), () -> assertThat(count("user_notification_setting")).isEqualTo(1));
    }

    // ---------------------------------------------------------------- 도우미

    private void repeat(Runnable reset, IntFunction<Request> request, int parallel,
                        Collection<String> allowed, Runnable check) {
        Map<String, Integer> seen = new TreeMap<>();
        List<String> wrong = new ArrayList<>();
        for (int round = 0; round < ROUNDS; round++) {
            reset.run();
            List<Reply> replies = together(request, parallel);
            replies.forEach(r -> seen.merge(r.summary(), 1, Integer::sum));
            if (replies.stream().noneMatch(r -> r.status() == 200)) {
                wrong.add(round + "번째: 성공한 요청이 없음");
            }
            try {
                check.run();
            } catch (Throwable e) {
                wrong.add(round + "번째: " + String.valueOf(e.getMessage()).strip().replaceAll("\\s+", " "));
            }
        }
        System.out.println("[겹침] " + request.apply(0).method() + " "
                + request.apply(0).path().replaceAll("\\d{2,}", "N") + " " + seen + " 결과 어긋남 " + wrong.size());
        assertThat(seen.keySet()).as("응답 %s, 어긋난 결과 %s", seen, wrong).isSubsetOf(allowed);
        assertThat(wrong).isEmpty();
    }

    private List<Reply> together(IntFunction<Request> request, int parallel) {
        CountDownLatch start = new CountDownLatch(1);
        try (ExecutorService pool = Executors.newFixedThreadPool(parallel)) {
            List<Future<Reply>> futures = new ArrayList<>();
            for (int i = 0; i < parallel; i++) {
                Request r = request.apply(i);
                futures.add(pool.submit(() -> {
                    start.await();
                    return send(r);
                }));
            }
            start.countDown();
            List<Reply> replies = new ArrayList<>();
            for (Future<Reply> f : futures) {
                replies.add(f.get());
            }
            return replies;
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private Reply send(Request r) throws Exception {
        HttpRequest.Builder b = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + r.path()))
                .header("Content-Type", "application/json")
                .method(r.method(), r.body() == null ? HttpRequest.BodyPublishers.noBody()
                        : HttpRequest.BodyPublishers.ofString(r.body()));
        if (r.role() != null) {
            b.header("Authorization", "Bearer " + jwt.generateAccessToken(r.userId(), r.role(), r.session()));
        }
        HttpResponse<String> response = http.send(b.build(), HttpResponse.BodyHandlers.ofString());
        return new Reply(response.statusCode(), JSON.readTree(response.body().isEmpty() ? "{}" : response.body()));
    }

    private Request member(long userId, String method, String path, String body) {
        return new Request(userId, "MEMBER", method, path, body);
    }

    private Request admin(String method, String path, String body) {
        return new Request(admin, "ADMIN", method, path, body);
    }

    private long user(String studentNo, String role, Long groupId) {
        return insert("INSERT INTO users(student_no,name,role,status,is_leader,group_id,created_at) "
                + "VALUES(?,'시험',?,'ACTIVE',0,?,NOW())", studentNo, role, groupId);
    }

    private long activity(long groupId, String date) {
        return insert("INSERT INTO activity(group_id,activity_date,activity_type,is_cancelled,created_by,created_at) "
                + "VALUES(?,?,'REGULAR',0,'AUTO',NOW())", groupId, date);
    }

    /** 한 줄 넣고 id를 돌려준다 (MariaDB의 RETURNING) */
    private long insert(String sql, Object... args) {
        return db.queryForObject(sql + " RETURNING id", Long.class, args);
    }

    private int count(String table) {
        return db.queryForObject("SELECT COUNT(*) FROM " + table, Integer.class);
    }

    /** 이 테스트의 DB는 빈 시험용이다 (SmashApplicationTests의 설명). 다른 테스트에 남지 않게 끝에도 지운다 */
    private void wipe() {
        for (String table : List.of("participation", "poll_votes", "poll_options", "polls", "taxi_settlement_payment",
                "taxi_settlement", "transport_member", "transport_group", "dues_round_payment", "dues_reminder_log",
                "dues_round_amount", "dues_round", "group_account", "activity_photo", "activity", "application_answer",
                "application_memo", "application", "form_question", "application_form", "member_availability",
                "member_note", "schedule", "fcm_token", "refresh_token", "user_notification_setting", "dues_payment",
                "activity_schedule", "semester", "free_period", "invite_code", "club_groups", "users")) {
            db.update("DELETE FROM " + table);
        }
    }

    @org.junit.jupiter.api.AfterEach
    void cleanUp() {
        wipe();
    }
}
