package com.smash.domain.availability;

import com.smash.domain.group.Group;
import com.smash.domain.user.User;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;

import java.util.List;
import java.util.Set;

public interface MemberAvailabilityRepository extends JpaRepository<MemberAvailability, Long> {

    // 전체 초기화. 한 문장으로 지우고 지운 수를 돌려준다
    @Modifying
    @Query("DELETE FROM MemberAvailability a")
    int deleteEvery();

    List<MemberAvailability> findByUser(User user);

    void deleteByUser(User user);

    List<MemberAvailability> findByGroupId(Long groupId);

    // 가능 요일을 1개 이상 낸 사용자 id 전체 (제출 현황이 한 번의 쿼리로 대상과 대조한다)
    @Query("SELECT DISTINCT a.user.id FROM MemberAvailability a")
    Set<Long> findSubmittedUserIds();


}
