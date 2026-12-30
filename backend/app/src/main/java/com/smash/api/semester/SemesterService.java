package com.smash.api.semester;

import com.smash.common.exception.BusinessException;
import com.smash.domain.semester.Semester;
import com.smash.domain.semester.SemesterRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Clock;
import java.time.LocalDate;
import java.util.Comparator;
import java.util.List;
import java.util.function.Predicate;

/**
 * 학기 일정. 날짜는 양 끝을 포함한다.
 * 활동은 학기 안에서만 만들어진다. 등록된 학기가 하나도 없으면 제한하지 않는다 (배포 직후 투표가 끊기는 사고 방지).
 * 이미 만든 활동은 지우지 않는다: 학기를 고치거나 지워도 앞으로 만들 활동에만 적용된다.
 */
@Service
public class SemesterService {

    private final SemesterRepository semesterRepository;
    private final Clock clock; // 오늘 판정에 쓰는 시계 (테스트에서 고정 시계를 넣는다)

    /** 운영용: JVM 기본 시간대(SmashApplication에서 Asia/Seoul로 고정)의 시계를 쓴다. ActivityScheduler의 LocalDate.now()와 같은 기준이다 */
    @Autowired
    public SemesterService(SemesterRepository semesterRepository) {
        this(semesterRepository, Clock.systemDefaultZone());
    }

    /** 테스트용: 고정 시계를 넣는다 (FreePeriodService와 같은 방식) */
    SemesterService(SemesterRepository semesterRepository, Clock clock) {
        this.semesterRepository = semesterRepository;
        this.clock = clock;
    }

    // 시작일 오름차순, 서버 오늘 기준 상태 포함
    @Transactional(readOnly = true)
    public List<SemesterResponse> getAll() {
        LocalDate today = today();
        return semesterRepository.findAll().stream()
                .sorted(Comparator.comparing(Semester::getStartDate))
                .map(s -> SemesterResponse.of(s, today))
                .toList();
    }

    // 추가 (순서: 종강일이 시작일보다 앞서는가 → 이미 끝났는가 → 겹치는가)
    @Transactional
    public SemesterResponse add(SemesterRequest request) {
        semesterRepository.findAllForUpdate(); // 겹치는 기간 검사가 차례로 돌게 한다. 첫 조회여야 한다
        validate(request, null);

        Semester created = semesterRepository.save(
                Semester.builder()
                        .startDate(request.getStartDate()).endDate(request.getEndDate()).build());

        return SemesterResponse.of(created, today());
    }

    // 수정 (이미 끝난 학기는 거절. 검증은 추가와 같고, 겹침 검사에서 자기 자신은 뺀다)
    @Transactional
    public SemesterResponse update(Long id, SemesterRequest request) {
        semesterRepository.findAllForUpdate(); // 겹치는 기간 검사가 차례로 돌게 한다. 첫 조회여야 한다
        Semester semester = find(id);
        rejectIfEnded(semester, "이미 끝난 학기는 수정할 수 없습니다.");

        validate(request, id);
        semester.update(request.getStartDate(), request.getEndDate());

        return SemesterResponse.of(semester, today());
    }

    // 삭제 (이미 끝난 학기는 거절)
    @Transactional
    public void delete(Long id) {
        semesterRepository.findAllForUpdate(); // 겹치는 기간 검사가 차례로 돌게 한다. 첫 조회여야 한다
        Semester semester = find(id);
        rejectIfEnded(semester, "이미 끝난 학기는 삭제할 수 없습니다.");
        semesterRepository.delete(semester);
    }

    // 부원용: 지금이 학기 중인지, 다음 학기는 언제인지
    @Transactional(readOnly = true)
    public SemesterCurrentResponse getCurrent() {
        LocalDate today = today();
        List<Semester> all = semesterRepository.findAll();

        Semester current = all.stream().filter(s -> s.contains(today)).findFirst().orElse(null);
        Semester next = all.stream()
                .filter(s -> s.getStartDate().isAfter(today))
                .min(Comparator.comparing(Semester::getStartDate))
                .orElse(null);

        return SemesterCurrentResponse.builder()
                .registered(!all.isEmpty())
                .inSemester(all.isEmpty() || current != null)
                .current(current == null ? null : SemesterCurrentResponse.Range.of(current))
                .next(next == null ? null : SemesterCurrentResponse.Range.of(next))
                .today(today)
                .build();
    }

    /**
     * 그 날짜에 활동을 만들어도 되는가: 등록된 학기가 없으면 true, 있으면 어느 학기에든 속할 때만 true.
     * 활동 생성(크론, 서버 시작)과 달력 예측이 모두 이 판정을 쓴다.
     */
    @Transactional(readOnly = true)
    public boolean isActivityDay(LocalDate date) {
        return activityDayRule().test(date);
    }

    /** 같은 판정을 한 번만 조회해서 여러 날짜에 쓴다 (달력이 한 달을 돌 때 날짜마다 조회하지 않게) */
    @Transactional(readOnly = true)
    public Predicate<LocalDate> activityDayRule() {
        List<Semester> all = List.copyOf(semesterRepository.findAll());
        return date -> all.isEmpty() || all.stream().anyMatch(s -> s.contains(date));
    }

    /** 서버 오늘 (Asia/Seoul) */
    public LocalDate today() {
        return LocalDate.now(clock);
    }

    private Semester find(Long id) {
        return semesterRepository.findById(id)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "해당 학기를 찾을 수 없습니다."));
    }

    private void rejectIfEnded(Semester semester, String message) {
        if (semester.getEndDate().isBefore(today())) {
            throw new BusinessException("INVALID_INPUT", message);
        }
    }

    // 순서: 종강일이 시작일보다 앞서는가 → 이미 끝난 기간인가 → 다른 학기와 겹치는가.
    // 종강일이 오늘인 학기와, 시작일은 지났지만 종강일이 오늘 이후인 "진행 중" 학기는 허용한다
    private void validate(SemesterRequest request, Long selfId) {
        LocalDate start = request.getStartDate();
        LocalDate end = request.getEndDate();

        if (end.isBefore(start)) {
            throw new BusinessException(
                    "INVALID_INPUT", "종강일은 시작일보다 빠를 수 없습니다.");
        }

        if (end.isBefore(today())) {
            throw new BusinessException(
                    "INVALID_INPUT", "이미 끝난 학기는 등록할 수 없습니다.");
        }

        // 두 기간 [s, e]와 [S, E]는 s <= E 이고 S <= e이면 겹친다 (하루만 맞닿아도 겹친다)
        boolean overlaps = semesterRepository.findAll().stream()
                .filter(existing -> selfId == null || !selfId.equals(existing.getId()))
                .anyMatch(existing ->
                        !start.isAfter(existing.getEndDate()) &&
                                !existing.getStartDate().isAfter(end));

        if (overlaps) {
            throw new BusinessException(
                    "OVERLAPPING_PERIOD", "이미 등록된 학기와 겹칩니다.");
        }
    }
}
