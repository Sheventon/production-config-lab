package com.example.configdemo.flags;

import java.util.Optional;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

interface FeatureFlagRepository extends JpaRepository<FeatureFlag, String> {
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select flag from FeatureFlag flag where flag.name = :name")
    Optional<FeatureFlag> findForUpdate(@Param("name") String name);
}
