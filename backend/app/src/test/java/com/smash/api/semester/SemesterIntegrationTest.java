package com.smash.api.semester;

import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.activity.CreatedBy;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.semester.Semester;
import com.smash.domain.semester.SemesterRepository;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 학기 테이블과 서비스를 진짜 DB(H2)로: 저장과 조회, 겹침, 지난 학기 삭제 거절, 삭제가 기존 활동을 건드리지 않는 것.
 * 서버 오늘(실제 시계) 기준으로 날짜를 만든다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import(SemesterService.class)
class SemesterIntegrationTest {

    @Autowired SemesterService semesterService;
    @Autowired SemesterRepository semesterRepository;
    @Autowired ActivityRepository activityRepository;
    @Autowired GroupRepository groupRepository;

    private static SemesterRequest request(LocalDate s, LocalDate e) {
        SemesterRequest r = new SemesterRequest();
        r.setStartDate(s);
        r.setEndDate(e);
        return r;
    }

    @Test
    @DisplayName("저장하면 id와 createdAt이 생기고 목록에 시작일 순으로 나온다")
    void saveAndList() {
        LocalDate today = semesterService.today();
        semesterService.add(request(today.plusDays(100), today.plusDays(200)));
        SemesterResponse first = semesterService.add(request(today.minusDays(10), today.plusDays(50)));

        List<SemesterResponse> all = semesterService.getAll();

        assertThat(all).hasSize(2);
        assertThat(all.get(0).getId()).isEqualTo(first.getId());
        assertThat(all.get(0).getStatus()).isEqualTo(SemesterStatus.ONGOING);
        assertThat(all.get(1).getStatus()).isEqualTo(SemesterStatus.UPCOMING);
        assertThat(semesterRepository.findById(first.getId()).orElseThrow().getCreatedAt()).isNotNull();
    }

    @Test
    @DisplayName("진짜 DB에서 겹침 검사: 새 기간이 기존 안에서 시작하면 OVERLAPPING_PERIOD")
    void overlapAgainstDb() {
        LocalDate today = semesterService.today();
        semesterService.add(request(today.plusDays(10), today.plusDays(100)));

        Throwable t = catchThrowable(() -> semesterService.add(request(today.plusDays(50), today.plusDays(150))));

        assertThat(t).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) t).getCode()).isEqualTo("OVERLAPPING_PERIOD");
        assertThat(semesterRepository.count()).isEqualTo(1);
    }

    @Test
    @DisplayName("수정은 자기 자신을 겹침에서 빼고, 값이 DB에 반영된다")
    void updateAgainstDb() {
        LocalDate today = semesterService.today();
        SemesterResponse saved = semesterService.add(request(today.plusDays(10), today.plusDays(100)));

        semesterService.update(saved.getId(), request(today.plusDays(10), today.plusDays(120)));

        assertThat(semesterRepository.findById(saved.getId()).orElseThrow().getEndDate())
                .isEqualTo(today.plusDays(120));
    }

    @Test
    @DisplayName("이미 끝난 학기(DB에 직접 저장)는 수정과 삭제가 INVALID_INPUT으로 거절된다")
    void endedSemester_updateDeleteRejected() {
        LocalDate today = semesterService.today();
        Semester ended = semesterRepository.save(
                Semester.builder().startDate(today.minusDays(120)).endDate(today.minusDays(1)).build());

        Throwable u = catchThrowable(() -> semesterService.update(ended.getId(),
                request(today.minusDays(120), today.plusDays(10))));
        Throwable d = catchThrowable(() -> semesterService.delete(ended.getId()));

        assertThat(((BusinessException) u).getCode()).isEqualTo("INVALID_INPUT");
        assertThat(((BusinessException) d).getCode()).isEqualTo("INVALID_INPUT");
        assertThat(semesterRepository.findById(ended.getId())).isPresent();
    }

    @Test
    @DisplayName("진행 중인 학기를 지워도 이미 만든 활동은 그대로다 (앞으로 만들 활동에만 적용)")
    void deleteOngoing_keepsActivities() {
        LocalDate today = semesterService.today();
        SemesterResponse saved = semesterService.add(request(today.minusDays(10), today.plusDays(50)));
        Group group = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.WED).timeSlot(TimeSlot.SLOT_13_15).build());
        activityRepository.save(Activity.builder().group(group).activityDate(today)
                .activityType(ActivityType.REGULAR).createdBy(CreatedBy.AUTO).build());

        semesterService.delete(saved.getId());

        assertThat(semesterRepository.count()).isZero();
        assertThat(activityRepository.findByActivityDate(today)).hasSize(1);
    }

    @Test
    @DisplayName("활동일 판정과 current가 진짜 DB의 학기를 읽는다")
    void ruleAndCurrentAgainstDb() {
        LocalDate today = semesterService.today();
        assertThat(semesterService.isActivityDay(today)).isTrue(); // 학기 0개

        semesterService.add(request(today.plusDays(30), today.plusDays(100)));

        assertThat(semesterService.isActivityDay(today)).isFalse();
        assertThat(semesterService.isActivityDay(today.plusDays(30))).isTrue();
        assertThat(semesterService.isActivityDay(today.plusDays(100))).isTrue();
        assertThat(semesterService.isActivityDay(today.plusDays(101))).isFalse();

        SemesterCurrentResponse cur = semesterService.getCurrent();
        assertThat(cur.isRegistered()).isTrue();
        assertThat(cur.isInSemester()).isFalse();
        assertThat(cur.getNext().getStartDate()).isEqualTo(today.plusDays(30));
        assertThat(cur.getToday()).isEqualTo(today);
    }
}
