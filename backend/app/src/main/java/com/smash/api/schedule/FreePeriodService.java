package com.smash.api.schedule;

import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.FreePeriod;
import com.smash.domain.activity.FreePeriodRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Clock;
import java.time.LocalDate;
import java.util.List;

/**
 * 자유활동 기간. 날짜는 양끝을 포함한다 (시작일과 종료일이 모두 그 기간에 든다).
 * 그 기간에 새로 만들어지는 활동이 자유활동이 된다 (이미 만들어진 활동은 바뀌지 않는다: ActivityScheduler).
 */
@Service
public class FreePeriodService {

    private final FreePeriodRepository freePeriodRepository;
    private final Clock clock; // 지난 기간 판정에 쓰는 시계 (테스트에서 고정 시계를 넣는다)

    /** 운영용: JVM 기본 시간대(SmashApplication에서 Asia/Seoul로 고정)의 시계를 쓴다. ActivityScheduler의 LocalDate.now()와 같은 기준이다 */
    @Autowired
    public FreePeriodService(FreePeriodRepository freePeriodRepository) {
        this(freePeriodRepository, Clock.systemDefaultZone());
    }

    /** 테스트용: 고정 시계를 넣는다 (ApplicationService와 같은 방식) */
    FreePeriodService(FreePeriodRepository freePeriodRepository, Clock clock) {
        this.freePeriodRepository = freePeriodRepository;
        this.clock = clock;
    }

    // 전체 조회
    @Transactional(readOnly = true)
    public List<FreePeriodResponse> getAll() {
        return freePeriodRepository.findAll().stream()
                .map(FreePeriodResponse::of)
                .sorted((a,b) -> a.getStartDate().compareTo(b.getStartDate()))
                .toList();
    }

    // 추가 (기존 기간과 하루라도 겹치면 거부)
    @Transactional
    public FreePeriodResponse add(FreePeriodRequest request) {
        freePeriodRepository.findAllForUpdate(); // 겹치는 기간 검사가 차례로 돌게 한다. 첫 조회여야 한다
        validate(request, null);

        FreePeriod created = freePeriodRepository.save(
                FreePeriod.builder()
                        .startDate(request.getStartDate()).endDate(request.getEndDate()).build()
        );

        return FreePeriodResponse.of(created);
    }

    // 수정 (검증은 추가와 같고, 겹침 검사에서 자기 자신은 뺀다)
    @Transactional
    public FreePeriodResponse update(Long id, FreePeriodRequest request) {
        freePeriodRepository.findAllForUpdate(); // 겹치는 기간 검사가 차례로 돌게 한다. 첫 조회여야 한다
        FreePeriod period = freePeriodRepository.findById(id)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "해당 기간을 찾을 수 없습니다."
                ));

        validate(request, id);
        period.update(request.getStartDate(), request.getEndDate());

        return FreePeriodResponse.of(period);
    }

    // 개발 삭제
    @Transactional
    public void delete(Long id) {
        freePeriodRepository.findAllForUpdate(); // 겹치는 기간 검사가 차례로 돌게 한다. 첫 조회여야 한다
        if (!freePeriodRepository.existsById(id)) {
            throw new BusinessException(
                    "RESOURCE_NOT_FOUND", "해당 기간을 찾을 수 없습니다."
            );
        }
        freePeriodRepository.deleteById(id);
    }

    // 순서: 종료일이 시작일보다 앞서는가 → 이미 끝난 기간인가 → 다른 기간과 겹치는가.
    // 종료일이 오늘인 기간과, 시작일은 지났지만 종료일이 오늘 이후인 "진행 중" 기간은 허용한다
    private void validate(FreePeriodRequest request, Long selfId) {
        LocalDate start = request.getStartDate();
        LocalDate end = request.getEndDate();

        if (end.isBefore(start)) {
            throw new BusinessException(
                    "INVALID_INPUT", "종료일은 시작일보다 빠를 수 없습니다."
            );
        }

        if (end.isBefore(LocalDate.now(clock))) {
            throw new BusinessException(
                    "INVALID_INPUT", "이미 끝난 기간은 등록할 수 없습니다."
            );
        }

        // 두 기간 [s, e]와 [S, E]는 s <= E 이고 S <= e이면 겹친다 (하루만 맞닿아도 겹친다)
        boolean overlaps = freePeriodRepository.findAll().stream()
                .filter(existing -> selfId == null || !selfId.equals(existing.getId()))
                .anyMatch(existing ->
                        !start.isAfter(existing.getEndDate()) &&
                                !existing.getStartDate().isAfter(end));

        if (overlaps) {
            throw new BusinessException(
                    "OVERLAPPING_PERIOD", "이미 등록된 기간과 겹칩니다."
            );
        }
    }
}
