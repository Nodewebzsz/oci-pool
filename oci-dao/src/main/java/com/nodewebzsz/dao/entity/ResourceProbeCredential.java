package com.nodewebzsz.dao.entity;

import lombok.Getter;
import lombok.Setter;

import javax.persistence.Column;
import javax.persistence.Entity;
import javax.persistence.Id;
import javax.persistence.Index;
import javax.persistence.Table;

@Getter
@Setter
@Entity
@Table(name = "resource_probe_credential", indexes = {
        @Index(name = "resource_probe_active", columnList = "active_hash", unique = true),
        @Index(name = "resource_probe_pending", columnList = "pending_hash", unique = true),
        @Index(name = "resource_probe_install", columnList = "install_hash", unique = true)})
public class ResourceProbeCredential {
    @Id
    private Long instanceId;
    @Column(nullable = false)
    private String cloudInstanceId;
    @Column(name = "active_hash", length = 64)
    private String activeHash;
    @Column(length = 16)
    private String activeFormat;
    @Column(name = "pending_hash", length = 64)
    private String pendingHash;
    @Column(length = 16)
    private String pendingFormat;
    private Long pendingExpiresAt;
    @Column(name = "install_hash", length = 64)
    private String installHash;
    @Column(length = 16)
    private String installFormat;
    private Long installExpiresAt;
    private Long lastAuthenticatedReportAt;
}
