package com.nodewebzsz.ocimonitor.service;

public class ResourceProbeAuthorizationException extends RuntimeException {
    public ResourceProbeAuthorizationException() {
        super("Invalid resource probe credential");
    }
}
