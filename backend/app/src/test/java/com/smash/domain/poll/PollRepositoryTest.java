package com.smash.domain.poll;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;

import java.time.LocalDateTime;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/** 진행 중인 투표 조회(GET /polls?status=open의 기준): Poll.isExpired()의 반대와 같아야 한다. */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
class PollRepositoryTest {

    @Autowired PollRepository pollRepository;

    private static final LocalDateTime NOW = LocalDateTime.of(2026, 7, 10, 12, 0, 0);

    private Poll save(String title, LocalDateTime closedAt) {
        Poll poll = pollRepository.saveAndFlush(Poll.builder()
                .title(title)
                .isAnonymous(false)
                .closedAt(closedAt)
                .build());
        // createdAt은 저장 시각이라 같은 순간에 저장하면 순서가 같아질 수 있다
        try {
            Thread.sleep(5);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
        return poll;
    }

    private List<String> openTitles() {
        return pollRepository.findOpenOrderByCreatedAtDesc(NOW).stream().map(Poll::getTitle).toList();
    }

    @BeforeEach
    void clean() {
        pollRepository.deleteAll();
    }

    @Test
    @DisplayName("마감 시각이 아직 안 지난 투표와 마감 시각이 없는(수동 종료) 투표가 진행 중이다")
    void open_futureAndNoDeadline() {
        save("미래 마감", NOW.plusHours(1));
        save("마감 없음", null);

        assertThat(openTitles()).containsExactlyInAnyOrder("미래 마감", "마감 없음");
    }

    @Test
    @DisplayName("마감 시각이 지난 투표는 진행 중이 아니다")
    void open_excludesPastDeadline() {
        save("지난 마감", NOW.minusSeconds(1));
        save("진행", NOW.plusMinutes(1));

        assertThat(openTitles()).containsExactly("진행");
    }

    @Test
    @DisplayName("마감 시각과 같은 순간은 아직 진행 중이다 (Poll.isExpired는 now가 마감 시각보다 뒤일 때만 마감)")
    void open_exactlyAtDeadlineIsStillOpen() {
        save("정각", NOW);

        assertThat(openTitles()).containsExactly("정각");
    }

    @Test
    @DisplayName("수동 종료한 투표는 마감 시각이 남아 있어도 진행 중이 아니다")
    void open_excludesManuallyClosed() {
        Poll closedManually = save("수동 종료", NOW.plusDays(1));
        Poll closedNoDeadline = save("마감 없이 종료", null);
        save("진행", null);
        closedManually.close();
        closedNoDeadline.close();
        pollRepository.flush();

        assertThat(openTitles()).containsExactly("진행");
    }

    @Test
    @DisplayName("최신 투표가 먼저 온다")
    void open_newestFirst() {
        save("첫째", NOW.plusDays(1));
        save("둘째", null);
        save("셋째", NOW.plusDays(2));

        assertThat(openTitles()).containsExactly("셋째", "둘째", "첫째");
    }

    @Test
    @DisplayName("진행 중 조회의 결과는 Poll.isExpired()가 false인 투표와 같다 (전체 조회와의 일관성)")
    void open_matchesIsExpiredFalse() {
        LocalDateTime real = LocalDateTime.now();
        save("과거", real.minusHours(1));
        save("미래", real.plusHours(1));
        save("없음", null);
        Poll closed = save("종료", real.plusHours(1));
        closed.close();
        pollRepository.flush();

        List<String> viaQuery = pollRepository.findOpenOrderByCreatedAtDesc(real).stream().map(Poll::getTitle).toList();
        List<String> viaFilter = pollRepository.findAllByOrderByCreatedAtDesc().stream()
                .filter(p -> !p.isExpired()).map(Poll::getTitle).toList();

        assertThat(viaQuery).containsExactlyElementsOf(viaFilter);
        assertThat(viaQuery).containsExactly("없음", "미래");
    }

    @Test
    @DisplayName("진행 중인 투표가 하나도 없으면 빈 목록")
    void open_empty() {
        save("지난 마감", NOW.minusDays(1));

        assertThat(openTitles()).isEmpty();
    }
}
