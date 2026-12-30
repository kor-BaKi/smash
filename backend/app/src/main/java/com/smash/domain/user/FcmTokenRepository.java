package com.smash.domain.user;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface FcmTokenRepository extends JpaRepository<FcmToken, Long> {

    // 이미 있는 기기 토큰의 주인을 바꾼다. 읽지 않고 한 문장으로 바꿔서 겹친 요청과 부딪치지 않는다
    @Modifying
    @Query("UPDATE FcmToken t SET t.user = :user, t.deviceType = :deviceType WHERE t.token = :token")
    int assign(@Param("token") String token, @Param("user") User user, @Param("deviceType") String deviceType);


    // 유저의 모든 토큰 조회 (여러 기기)
    List<FcmToken> findByUser(User user);

    // 주어진 유저들 중 토큰이 하나라도 있는 유저 id (회비 푸시가 토큰 없는 사용자를 건너뛰고 인원을 셀 때)
    @Query("SELECT DISTINCT t.user.id FROM FcmToken t WHERE t.user.id IN :userIds")
    List<Long> findUserIdsWithToken(@Param("userIds") Collection<Long> userIds);

    // 토큰으로 조회 (중복 방지용)
    Optional<FcmToken> findByToken(String token);

    // 유저의 모든 토큰 삭제 (탈퇴 시)
    void deleteByUser(User user);

    // 로그아웃할 때의 삭제. 먼저 읽고 지우면 로그아웃이 겹칠 때 MariaDB가 1020 오류를 내므로 한 문장으로 지운다 (이미 없으면 0건)
    @Modifying
    @Query("DELETE FROM FcmToken t WHERE t.user.id = :userId")
    void deleteAllOfUser(@Param("userId") Long userId);

    @Modifying
    @Query("DELETE FROM FcmToken t WHERE t.user.id = :userId AND t.token = :token")
    void deleteOneOfUser(@Param("userId") Long userId, @Param("token") String token);

    // 방금 등록한 토큰만 남긴다
    @Modifying
    @Query("DELETE FROM FcmToken t WHERE t.user.id = :userId AND t.token <> :token")
    void deleteOthersOfUser(@Param("userId") Long userId, @Param("token") String token);

    @Modifying
    @Transactional(propagation = Propagation.REQUIRES_NEW) // REQUIRES_NEW가 필요한 이유는 호출하는 스케줄러가 @Transactional(readOnly = true)라서, 같은 트랜잭션에 참여하면 삭제가 반영되지 않기 때문
    void deleteByToken(String token);
}
