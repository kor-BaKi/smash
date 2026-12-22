package com.smash.api.semester;

import com.smash.scheduler.ActivityScheduler;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import java.time.Clock;
import java.time.LocalDate;

/**
 * 학기 저장 뒤에 오늘 활동을 바로 만든다.
 *
 * 이 클래스에는 @Transactional이 없다: SemesterService.add/update가 반환될 때 이미 커밋돼 있고,
 * 그 뒤에 활동 생성을 따로 부른다. 그래서 활동 생성이 예외로 실패해도 학기 저장은 되돌아가지 않는다
 * (예외는 잡아서 로그만 남기고, API 응답에도 영향이 없다).
 * 삭제에서는 활동을 만들지 않는다.
 */
@Slf4j
@Service
public class SemesterFacade {

    private final SemesterService semesterService;
    private final ActivityScheduler activityScheduler;
    private final Clock clock;

    @Autowired
    public SemesterFacade(SemesterService semesterService, ActivityScheduler activityScheduler) {
        this(semesterService, activityScheduler, Clock.systemDefaultZone());
    }

    SemesterFacade(SemesterService semesterService, ActivityScheduler activityScheduler, Clock clock) {
        this.semesterService = semesterService;
        this.activityScheduler = activityScheduler;
        this.clock = clock;
    }

    public SemesterResponse add(SemesterRequest request) {
        SemesterResponse saved = semesterService.add(request); // 여기서 커밋된다
        createTodayIfInside(saved);
        return saved;
    }

    public SemesterResponse update(Long id, SemesterRequest request) {
        SemesterResponse saved = semesterService.update(id, request); // 여기서 커밋된다
        createTodayIfInside(saved);
        return saved;
    }

    public void delete(Long id) {
        semesterService.delete(id);
    }

    private void createTodayIfInside(SemesterResponse saved) {
        LocalDate today = LocalDate.now(clock);
        if (today.isBefore(saved.getStartDate()) || today.isAfter(saved.getEndDate())) {
            return;
        }
        try {
            activityScheduler.createActivitiesFor(today);
        } catch (Exception e) {
            // 학기는 이미 저장됐다. 오늘 활동은 서버를 다시 시작하거나 학기를 다시 저장하면 만들어진다
            log.error("학기 저장 뒤 오늘 활동 생성에 실패했습니다: {}", today, e);
        }
    }
}
