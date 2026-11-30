package com.nodewebzsz.dao.repository;

import com.nodewebzsz.dao.entity.ResourceProbeCredential;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Optional;

public interface ResourceProbeCredentialRepository extends JpaRepository<ResourceProbeCredential, Long> {
    @Query("select c.instanceId from ResourceProbeCredential c where c.installHash = :hash")
    Optional<Long> findInstanceForInstall(@Param("hash") String hash);

    @Query("select c.instanceId from ResourceProbeCredential c where c.activeHash = :hash or c.pendingHash = :hash")
    Optional<Long> findInstanceForReport(@Param("hash") String hash);
}
