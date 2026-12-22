package com.smash.api.semester;

import com.smash.domain.semester.SemesterRepository;
import com.smash.scheduler.ActivityScheduler;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.verify;

/**
 * 학기 저장은 활동 생성과 분리돼 있다: 테스트를 감싸는 트랜잭션 없이 진짜 DB(H2)에 커밋한 뒤,
 * 활동 생성이 예외를 던져도 학기가 남아 있고 응답이 정상이다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Transactional(propagation = Propagation.NOT_SUPPORTED)
@Import({SemesterService.class, SemesterFacade.class})
class SemesterFacadeCommitTest {

    @Autowired SemesterFacade facade;
    @Autowired SemesterRepository semesterRepository;
    @MockitoBean ActivityScheduler activityScheduler;

    @AfterEach
    void cleanUp() {
        semesterRepository.deleteAll();
    }

    private static SemesterRequest request(LocalDate s, LocalDate e) {
        SemesterRequest r = new SemesterRequest();
        r.setStartDate(s);
        r.setEndDate(e);
        return r;
    }

    @Test
    @DisplayName("활동 생성이 예외를 던져도 학기는 커밋돼 남아 있고 추가는 정상 응답이다")
    void creationFailure_semesterStaysCommitted() {
        LocalDate today = LocalDate.now();
        doThrow(new RuntimeException("활동 생성 실패")).when(activityScheduler).createActivitiesFor(any());

        SemesterResponse res = facade.add(request(today.minusDays(1), today.plusDays(30)));

        assertThat(res.getId()).isNotNull();
        assertThat(semesterRepository.findById(res.getId())).isPresent(); // 롤백되지 않았다
        verify(activityScheduler).createActivitiesFor(today);
    }

    @Test
    @DisplayName("수정에서도 활동 생성이 실패해도 수정이 남는다")
    void updateCreationFailure_updateStays() {
        LocalDate today = LocalDate.now();
        SemesterResponse saved = facade.add(request(today.minusDays(1), today.plusDays(30)));
        doThrow(new RuntimeException("활동 생성 실패")).when(activityScheduler).createActivitiesFor(any());

        facade.update(saved.getId(), request(today.minusDays(1), today.plusDays(60)));

        assertThat(semesterRepository.findById(saved.getId()).orElseThrow().getEndDate())
                .isEqualTo(today.plusDays(60));
    }
}
