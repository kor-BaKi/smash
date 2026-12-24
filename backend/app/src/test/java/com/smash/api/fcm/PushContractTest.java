package com.smash.api.fcm;

import com.smash.api.fcm.FakeFirebase.Sent;
import com.smash.domain.activity.Activity;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.transport.TransportGroup;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * 정산, 투표, 활동 마감 알림이 누구에게 무엇을 보내는지. 옛 앱이 받고 있으므로 보내는 방식을 바꿔도 이 시험은 그대로여야 한다.
 * Firebase로 나가는 요청의 기기, 제목, 본문, data 전체를 비교한다.
 */
class PushContractTest extends PushTestBase {

    @Test
    @DisplayName("정산: 결제자를 뺀 동승자 중 정산 알림을 켠 사람의 모든 기기에 간다")
    void settlement() {
        User payer = member("김결제");
        User rider = member("이동승");
        device(rider, "이동승-tok2");
        User off = member("박꺼짐");
        settings(off, true, false, true);
        User noSetting = user("최설정없음", Role.MEMBER, Status.ACTIVE);
        device(noSetting, "최설정없음-tok");
        member("정남남"); // 같은 호차가 아니다
        Activity activity = activity(group(DayOfWeek.MON, TimeSlot.SLOT_13_15));
        TransportGroup car = car(activity, payer, rider, off, noSetting);

        settlementService.create(activity.getId(), car.getId(), settlementRequest(26000, true), payer.getId());
        finishSending();

        Map<String, String> data = Map.of("type", "SETTLEMENT",
                "activityId", activity.getId().toString(), "transportGroupId", car.getId().toString());
        assertThat(firebase.sent).containsExactlyInAnyOrder(
                new Sent("이동승-tok", "택시비 정산 요청", "6,500원을 김결제님께 송금해 주세요.", data),
                new Sent("이동승-tok2", "택시비 정산 요청", "6,500원을 김결제님께 송금해 주세요.", data));
    }

    @Test
    @DisplayName("투표: 만든 사람과 가입 대기까지 모든 계정 중 투표 알림을 켠 사람에게 간다")
    void poll() {
        User admin = user("임원", Role.ADMIN, Status.ACTIVE);
        settings(admin, true, false, false);
        device(admin, "임원-tok");
        member("가부원");
        User pending = user("나대기", Role.MEMBER, Status.PENDING);
        settings(pending, true, true, true);
        device(pending, "나대기-tok");
        User off = member("다꺼짐");
        settings(off, false, true, true);
        User noSetting = user("라설정없음", Role.MEMBER, Status.ACTIVE);
        device(noSetting, "라설정없음-tok");
        User noDevice = user("마기기없음", Role.MEMBER, Status.ACTIVE);
        settings(noDevice, true, true, true);

        Long id = pollService.create(admin.getId(), pollRequest("MT 날짜 정하기", true)).getId();
        finishSending();

        Map<String, String> data = Map.of("type", "POLL", "pollId", id.toString());
        assertThat(firebase.sent).containsExactlyInAnyOrder(
                new Sent("임원-tok", "새 투표가 열렸어요", "MT 날짜 정하기", data),
                new Sent("가부원-tok", "새 투표가 열렸어요", "MT 날짜 정하기", data),
                new Sent("나대기-tok", "새 투표가 열렸어요", "MT 날짜 정하기", data));
    }

    @Test
    @DisplayName("정산과 투표: 알림 보내기를 끄고 만들면 아무에게도 가지 않는다")
    void notRequested() {
        User payer = member("김결제");
        Activity activity = activity(group(DayOfWeek.MON, TimeSlot.SLOT_13_15));
        TransportGroup car = car(activity, payer, member("이동승"));

        settlementService.create(activity.getId(), car.getId(), settlementRequest(13000, false), payer.getId());
        pollService.create(payer.getId(), pollRequest("조용한 투표", false));
        finishSending();

        assertThat(firebase.sent).isEmpty();
    }

    @Test
    @DisplayName("활동 마감: 한 시간 뒤 시작하는 조에서 아직 응답하지 않았고 활동 알림을 켠 부원에게 간다")
    void activityReminder() {
        Group soon = group(DayOfWeek.WED, TimeSlot.SLOT_15_17);
        Group earlier = group(DayOfWeek.WED, TimeSlot.SLOT_13_15);
        User notYet = member("가부원");
        User answered = member("나응답");
        User off = member("다꺼짐");
        settings(off, true, true, false);
        User other = member("라다른조");
        join(soon, notYet, answered, off);
        join(earlier, other);
        Activity activity = activity(soon);
        activity(earlier);
        participationRepository.save(Participation.builder().activity(activity).user(answered)
                .type(ParticipationType.values()[0]).build());

        remindAt(14);

        assertThat(firebase.sent).containsExactly(new Sent("가부원-tok", "오늘 활동 마감 임박 ⏰",
                "수 3-5시 활동 참여 여부를 선택해주세요.",
                Map.of("type", "ACTIVITY", "activityId", activity.getId().toString())));
    }
}
