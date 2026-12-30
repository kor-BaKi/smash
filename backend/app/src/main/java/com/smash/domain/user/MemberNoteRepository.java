package com.smash.domain.user;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import java.time.LocalDateTime;
import java.util.List;

public interface MemberNoteRepository extends JpaRepository<MemberNote, Long> {

    boolean existsByMemberAndAdminAndContentAndCreatedAtAfter(User member, User admin, String content, LocalDateTime after);

    List<MemberNote> findByMemberAndAdminOrderByCreatedAtAsc(User member, User admin);
    // 한 문장으로 지운다: 두 번 눌러도 모두 성공한다 (이미 없으면 0건)
    @Modifying
    @Query("DELETE FROM MemberNote m WHERE m.id = :id")
    void deleteById(@Param("id") Long id);

    void deleteByMember(User member);
    void deleteByAdmin(User admin);
}