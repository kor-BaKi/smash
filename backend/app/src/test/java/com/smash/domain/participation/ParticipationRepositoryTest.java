package com.smash.domain.participation;

import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.CreatedBy;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
class ParticipationRepositoryTest {

    @Autowired ParticipationRepository participationRepository;
    @Autowired ActivityRepository activityRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired UserRepository userRepository;

    private User user;
    private Activity activity1;
    private Activity activity2;
    private Activity activity3;

    @BeforeEach
    void setUp() {
        Group group = groupRepository.save(Group.builder()
                .dayOfWeek(DayOfWeek.MON)
                .timeSlot(TimeSlot.SLOT_13_15)
                .build());

        user = userRepository.save(User.builder()
                .name("테스터")
                .studentNo("20250001")
                .password("password")
                .role(Role.MEMBER)
                .status(Status.ACTIVE)
                .build());

        activity1 = activityRepository.save(Activity.builder()
                .group(group)
                .activityDate(LocalDate.of(2026, 7, 1))
                .activityType(ActivityType.REGULAR)
                .createdBy(CreatedBy.AUTO)
                .build());

        activity2 = activityRepository.save(Activity.builder()
                .group(group)
                .activityDate(LocalDate.of(2026, 7, 2))
                .activityType(ActivityType.REGULAR)
                .createdBy(CreatedBy.AUTO)
                .build());

        activity3 = activityRepository.save(Activity.builder()
                .group(group)
                .activityDate(LocalDate.of(2026, 7, 3))
                .activityType(ActivityType.REGULAR)
                .createdBy(CreatedBy.AUTO)
                .build());
    }

    @Test
    @DisplayName("IN 쿼리로 여러 활동의 participation을 한 번에 조회한다")
    void findByActivityIdInAndUserId_returnsAllMatchingParticipations() {
        // given
        participationRepository.save(Participation.builder()
                .activity(activity1).user(user).type(ParticipationType.REGULAR).build());
        participationRepository.save(Participation.builder()
                .activity(activity2).user(user).type(ParticipationType.ABSENT).build());
        // activity3은 participation 없음

        // when
        List<Long> activityIds = List.of(activity1.getId(), activity2.getId(), activity3.getId());
        List<Participation> result = participationRepository
                .findByActivityIdInAndUserId(activityIds, user.getId());

        // then
        assertThat(result).hasSize(2);
        assertThat(result).extracting(p -> p.getActivity().getId())
                .containsExactlyInAnyOrder(activity1.getId(), activity2.getId());
    }

    @Test
    @DisplayName("participation이 없는 활동은 결과에 포함되지 않는다")
    void findByActivityIdInAndUserId_noParticipation_returnsEmpty() {
        // given — participation 없음

        // when
        List<Long> activityIds = List.of(activity1.getId(), activity2.getId());
        List<Participation> result = participationRepository
                .findByActivityIdInAndUserId(activityIds, user.getId());

        // then
        assertThat(result).isEmpty();
    }

    @Test
    @DisplayName("다른 사용자의 participation은 조회되지 않는다")
    void findByActivityIdInAndUserId_otherUser_notIncluded() {
        // given
        User otherUser = userRepository.save(User.builder()
                .name("다른사람")
                .studentNo("20250002")
                .password("password")
                .role(Role.MEMBER)
                .status(Status.ACTIVE)
                .build());

        participationRepository.save(Participation.builder()
                .activity(activity1).user(otherUser).type(ParticipationType.REGULAR).build());

        // when
        List<Long> activityIds = List.of(activity1.getId());
        List<Participation> result = participationRepository
                .findByActivityIdInAndUserId(activityIds, user.getId());

        // then
        assertThat(result).isEmpty();
    }

    // ---- E5: 충족 집계와 타조참 목록에서 취소된 활동 제외 ----

    private static final LocalDate JULY_START = LocalDate.of(2026, 7, 1);
    private static final LocalDate JULY_END = LocalDate.of(2026, 7, 31);

    private void respond(Activity activity, ParticipationType type) {
        participationRepository.save(Participation.builder()
                .activity(activity).user(user).type(type).build());
    }

    private int fulfilled() {
        return participationRepository.countFulfilledByUserAndMonth(user.getId(), JULY_START, JULY_END);
    }

    @Test
    @DisplayName("E5 충족: 취소된 활동의 REGULAR, CARRYOVER 응답은 세지 않는다")
    void countFulfilled_excludesCancelledActivities() {
        respond(activity1, ParticipationType.REGULAR);
        respond(activity2, ParticipationType.CARRYOVER);
        respond(activity3, ParticipationType.REGULAR);
        activity2.cancel(true);
        activity3.cancel(true);

        assertThat(fulfilled()).isEqualTo(1);
    }

    @Test
    @DisplayName("E5 충족: 취소되지 않은 활동의 REGULAR, CARRYOVER는 그대로 센다 (회귀)")
    void countFulfilled_countsActiveActivities() {
        respond(activity1, ParticipationType.REGULAR);
        respond(activity2, ParticipationType.CARRYOVER);
        respond(activity3, ParticipationType.REGULAR);

        assertThat(fulfilled()).isEqualTo(3);
    }

    @Test
    @DisplayName("E5 충족: 취소했다가 복구하면 다시 센다")
    void countFulfilled_restoredActivityCountsAgain() {
        respond(activity1, ParticipationType.REGULAR);
        activity1.cancel(true);
        assertThat(fulfilled()).isEqualTo(0);

        activity1.cancel(false);
        assertThat(fulfilled()).isEqualTo(1);
    }

    @Test
    @DisplayName("E5 충족: 불참, 자유활동 참여, 타조참은 취소와 상관없이 충족에 세지 않는다 (기존 규칙 유지)")
    void countFulfilled_otherTypesStillNotCounted() {
        respond(activity1, ParticipationType.ABSENT);
        respond(activity2, ParticipationType.FREE_ATTEND);
        respond(activity3, ParticipationType.OTHER_GROUP);

        assertThat(fulfilled()).isEqualTo(0);
    }

    @Test
    @DisplayName("E5 충족: 다른 달의 응답은 세지 않는다 (달 경계 유지)")
    void countFulfilled_monthBoundaryKept() {
        Group group = activity1.getGroup();
        Activity june = activityRepository.save(Activity.builder()
                .group(group).activityDate(LocalDate.of(2026, 6, 30))
                .activityType(ActivityType.REGULAR).createdBy(CreatedBy.AUTO).build());
        Activity august = activityRepository.save(Activity.builder()
                .group(group).activityDate(LocalDate.of(2026, 8, 1))
                .activityType(ActivityType.REGULAR).createdBy(CreatedBy.AUTO).build());
        respond(june, ParticipationType.REGULAR);
        respond(august, ParticipationType.REGULAR);
        respond(activity1, ParticipationType.REGULAR);

        assertThat(fulfilled()).isEqualTo(1);
    }

    @Test
    @DisplayName("E5 충족과 보장은 같은 기준이다: 활동 하나가 취소되면 보장 2회, 모두 참여해도 충족 2회이고 미달이 없다")
    void fulfilledAndGuaranteedUseSameBasis_allAttended() {
        respond(activity1, ParticipationType.REGULAR);
        respond(activity2, ParticipationType.REGULAR);
        respond(activity3, ParticipationType.REGULAR);
        activity3.cancel(true);

        int guaranteed = activityRepository
                .findRegularActivitiesByGroupAndMonth(activity1.getGroup().getId(), JULY_START, JULY_END).size();

        assertThat(guaranteed).isEqualTo(2);
        assertThat(fulfilled()).isEqualTo(2);
        assertThat(Math.max(0, guaranteed - fulfilled())).isEqualTo(0);
    }

    @Test
    @DisplayName("E5 취소된 날에만 응답했다면 미달이 가려지지 않는다: 보장 2회, 충족 1회, 미달 1회")
    void shortfallNotMaskedByCancelledActivityResponse() {
        respond(activity1, ParticipationType.REGULAR);
        respond(activity3, ParticipationType.REGULAR); // 이 활동은 취소된다
        activity3.cancel(true);

        int guaranteed = activityRepository
                .findRegularActivitiesByGroupAndMonth(activity1.getGroup().getId(), JULY_START, JULY_END).size();

        assertThat(guaranteed).isEqualTo(2);
        assertThat(fulfilled()).isEqualTo(1);
        assertThat(Math.max(0, guaranteed - fulfilled())).isEqualTo(1);
    }

    @Test
    @DisplayName("E5 타조참 목록: 취소된 활동의 타조참은 빠지고 나머지는 그대로 나온다")
    void findOtherGroup_excludesCancelledActivities() {
        respond(activity1, ParticipationType.OTHER_GROUP);
        respond(activity2, ParticipationType.OTHER_GROUP);
        respond(activity3, ParticipationType.REGULAR);
        activity2.cancel(true);

        List<Participation> result = participationRepository
                .findOtherGroupByUserAndMonth(user.getId(), JULY_START, JULY_END);

        assertThat(result).extracting(p -> p.getActivity().getId())
                .containsExactly(activity1.getId());
    }

    @Test
    @DisplayName("E5 타조참 목록: 취소를 복구하면 다시 나온다, 다른 달은 나오지 않는다")
    void findOtherGroup_restoredAndMonthBoundary() {
        respond(activity1, ParticipationType.OTHER_GROUP);
        activity1.cancel(true);
        assertThat(participationRepository.findOtherGroupByUserAndMonth(user.getId(), JULY_START, JULY_END)).isEmpty();

        activity1.cancel(false);
        assertThat(participationRepository.findOtherGroupByUserAndMonth(user.getId(), JULY_START, JULY_END)).hasSize(1);
        assertThat(participationRepository.findOtherGroupByUserAndMonth(
                user.getId(), LocalDate.of(2026, 8, 1), LocalDate.of(2026, 8, 31))).isEmpty();
    }
}