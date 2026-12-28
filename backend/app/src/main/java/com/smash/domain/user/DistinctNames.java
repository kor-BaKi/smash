package com.smash.domain.user;

import java.util.Collection;
import java.util.HashSet;
import java.util.Set;

/**
 * 화면에 이름과 함께 보여 줄 구분 이름을 정한다. 응답 하나를 만들 때 한 번만 만들어 모든 부원에 쓴다 (조회 한 번).
 * 활동 중인 부원 중 같은 이름이 둘 이상이고 구분 이름이 정해졌을 때만 값을 주고, 아니면 null이다.
 */
public final class DistinctNames {

    private final Set<String> sharedNames = new HashSet<>();

    private DistinctNames(Collection<String> activeNames) {
        Set<String> seen = new HashSet<>();
        for (String name : activeNames) {
            if (!seen.add(name)) {
                sharedNames.add(name);
            }
        }
    }

    public static DistinctNames load(UserRepository userRepository) {
        return new DistinctNames(userRepository.findActiveNames());
    }

    /** 활동 중인 부원 전체를 이미 읽었을 때 */
    public static DistinctNames among(Collection<User> allActiveMembers) {
        return new DistinctNames(allActiveMembers.stream().map(User::getName).toList());
    }

    /** 보여 줄 구분 이름 (필요 없으면 null) */
    public String of(User user) {
        return hasSameName(user) ? user.getDistinctName() : null;
    }

    /** 활동 중인 다른 부원과 이름이 같은가 (활동 중이 아닌 계정은 항상 false) */
    public boolean hasSameName(User user) {
        return user.getStatus() == Status.ACTIVE && user.getDeletedAt() == null
                && sharedNames.contains(user.getName());
    }
}
