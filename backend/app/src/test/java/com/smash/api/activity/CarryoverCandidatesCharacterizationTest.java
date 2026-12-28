package com.smash.api.activity;

import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.activity.CreatedBy;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import com.smash.scheduler.ActivityScheduler;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.mockito.Mockito;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;

/** 변경 전 이월 후보의 범위(같은 달)를 진짜 쿼리로 고정하는 특성 테스트 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@org.springframework.context.annotation.Import({com.smash.api.guarantee.GuaranteePeriodService.class, com.smash.config.ClockConfig.class})
class CarryoverCandidatesCharacterizationTest {

    @Autowired GroupRepository groupRepository;
    @Autowired UserRepository userRepository;
    @Autowired ActivityRepository activityRepository;
    @Autowired ParticipationRepository participationRepository;
    @Autowired com.smash.api.guarantee.GuaranteePeriodService periodService;

    ActivityService service;
    Group mon;
    User me;

    @BeforeEach
    void setUp() {
        service = new ActivityService(activityRepository, participationRepository, userRepository,
                Mockito.mock(ActivityScheduler.class), periodService, groupRepository,
                Mockito.mock(com.smash.api.guarantee.GuaranteeCounter.class));
        mon = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_13_15).build());
        User u = User.builder().studentNo("20260001").name("가").password("x").department("학과").phone("010")
                .role(Role.MEMBER).status(Status.ACTIVE).build();
        u.assignGroup(mon.getId());
        me = userRepository.save(u);
    }

    private Activity act(LocalDate date, ActivityType type, boolean cancelled) {
        Activity a = Activity.builder().group(mon).activityDate(date).activityType(type).createdBy(CreatedBy.AUTO).build();
        a.cancel(cancelled);
        return activityRepository.save(a);
    }

    @Test
    @DisplayName("후보는 응답하려는 활동이 속한 달력 월의 내 조 활동이다 (앞뒤 달, 취소, 자유활동, 자기 자신은 제외)")
    void candidates_sameCalendarMonth() {
        act(LocalDate.of(2026, 9, 28), ActivityType.REGULAR, false);   // 앞 달
        Activity oct5 = act(LocalDate.of(2026, 10, 5), ActivityType.REGULAR, false);
        Activity oct12 = act(LocalDate.of(2026, 10, 12), ActivityType.REGULAR, false);
        Activity oct19 = act(LocalDate.of(2026, 10, 19), ActivityType.REGULAR, false);
        act(LocalDate.of(2026, 10, 26), ActivityType.REGULAR, true);   // 취소
        Activity oct31free = act(LocalDate.of(2026, 10, 31), ActivityType.FREE, false);
        act(LocalDate.of(2026, 11, 2), ActivityType.REGULAR, false);   // 뒤 달

        var result = service.getCarryoverCandidates(me.getId(), oct12.getId());

        assertThat(result).extracting(c -> c.getTargetActivityId()).containsExactlyInAnyOrder(oct5.getId(), oct19.getId());
        assertThat(result).filteredOn(c -> c.getTargetActivityId().equals(oct5.getId()))
                .singleElement().satisfies(c -> assertThat(c.getStatus()).isEqualTo("PAST_ABSENT"));
        assertThat(result).filteredOn(c -> c.getTargetActivityId().equals(oct19.getId()))
                .singleElement().satisfies(c -> assertThat(c.getStatus()).isEqualTo("FUTURE"));
        assertThat(oct31free.getId()).isNotNull();
    }
}
