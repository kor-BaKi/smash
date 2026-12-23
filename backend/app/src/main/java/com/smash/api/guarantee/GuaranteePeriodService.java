package com.smash.api.guarantee;

import com.smash.domain.duesround.DuesRound;
import com.smash.domain.duesround.DuesRoundRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Clock;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.List;

/** 보장 기간을 돌려주는 단일 지점. 회차는 한 번의 조회로 읽는다. 날짜는 인자로 받고 "오늘"만 Clock(Asia/Seoul)에서 온다 */
@Service
public class GuaranteePeriodService {

    private final DuesRoundRepository roundRepository;
    private final Clock clock;

    public GuaranteePeriodService(DuesRoundRepository roundRepository, Clock clock) {
        this.roundRepository = roundRepository;
        this.clock = clock;
    }

    @Transactional(readOnly = true)
    public GuaranteePeriod periodFor(LocalDate date) {
        YearMonth month = YearMonth.from(date);
        return GuaranteePeriods.periodFor(date, spans(month.atDay(1), month.atEndOfMonth()));
    }

    /** from~to와 겹치는 모든 보장 기간 (시작일 순서) */
    @Transactional(readOnly = true)
    public List<GuaranteePeriod> periodsCovering(LocalDate from, LocalDate to) {
        return GuaranteePeriods.periodsCovering(from, to,
                spans(YearMonth.from(from).atDay(1), YearMonth.from(to).atEndOfMonth()));
    }

    /** 서버 오늘 (Asia/Seoul) */
    public LocalDate today() {
        return LocalDate.now(clock);
    }

    private List<GuaranteePeriods.RoundSpan> spans(LocalDate from, LocalDate to) {
        return roundRepository.findOverlapping(from, to).stream().map(GuaranteePeriodService::span).toList();
    }

    private static GuaranteePeriods.RoundSpan span(DuesRound r) {
        return new GuaranteePeriods.RoundSpan(r.getId(), r.getName(), r.getStartDate(), r.getEndDate());
    }
}
