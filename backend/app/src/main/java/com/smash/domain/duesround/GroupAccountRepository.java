package com.smash.domain.duesround;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface GroupAccountRepository extends JpaRepository<GroupAccount, Long> {

    Optional<GroupAccount> findByGroupId(Long groupId);
}
