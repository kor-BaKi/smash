package com.smash.api.dues;

import com.smash.domain.user.DistinctNames;
import com.smash.common.exception.BusinessException;
import com.smash.domain.dues.DuesPayment;
import com.smash.domain.dues.DuesPaymentRepository;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

// @deprecated 회비 회차(dues_round, /api/v1/admin/dues/rounds, /api/v1/me/dues)가 대체한다. 옛 앱 빌드가 이 API를 쓰므로 지우지 않는다 (앱이 모두 바뀐 뒤 정리).
@Slf4j
@Service
@RequiredArgsConstructor
public class DuesService {

    private final DuesPaymentRepository duesPaymentRepository;
    private final UserRepository userRepository;

    // 활동 중인 부원의 납부 현황 조회 (가입 전, 불합격, 삭제된 계정은 나오지 않는다)
    @Transactional
    public List<DuesResponse> getAll() {
        List<User> members = userRepository.findAllActiveMembersByName();
        DistinctNames names = DistinctNames.among(members);
        return members.stream()
                .map(user -> DuesResponse.of(user, duesPaymentRepository.existsByUser(user), names))
                .toList();
    }

    // 납부 처리
    @Transactional
    public void pay(Long userId) {
        User user = getUser(userId);

        if (duesPaymentRepository.existsByUser(user)) {
            throw new BusinessException("ALREADY_PAID", "이미 납부 처리된 부원입니다.");
        }

        duesPaymentRepository.save(DuesPayment.builder()
                .user(user)
                .build());
    }

    // 납부 취소
    @Transactional
    public void cancel(Long userId) {
        User user = getUser(userId);

        if (!duesPaymentRepository.existsByUser(user)) {
            throw new BusinessException("NOT_PAID", "납부 기록이 없습니다.");
        }

        duesPaymentRepository.deleteByUser(user);
    }

    // 전체 초기화: 지운 납부 기록 수를 돌려준다. 같은 트랜잭션에서 지우기 전에 센다. 로그에는 관리자 번호와 건수만 남긴다
    @Transactional
    public int reset(Long adminId) {
        int deleted = (int) duesPaymentRepository.count();
        duesPaymentRepository.deleteAll();
        log.info("회비 전체 초기화: adminId={}, deletedCount={}", adminId, deleted);
        return deleted;
    }

    private User getUser(Long userId) {
        return userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 부원입니다."));
    }
}
