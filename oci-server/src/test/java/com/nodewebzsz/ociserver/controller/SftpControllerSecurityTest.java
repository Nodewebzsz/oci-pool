package com.nodewebzsz.ociserver.controller;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

class SftpControllerSecurityTest {

    @Test
    void uploadPathRejectsPathTraversalAndControlChars() {
        assertEquals("/root/app.conf", SftpController.resolveRemoteUploadPath("/root/", "app.conf"));
        assertEquals("/root/explicit.conf", SftpController.resolveRemoteUploadPath("/root/explicit.conf", "../../evil"));

        String[] maliciousNames = {
                "../cron.d/pwn",
                "..\\cron.d\\pwn",
                "/etc/passwd",
                "sub/file.txt",
                "..",
                ".",
                "bad\0name.txt",
                "bad\r\nname.txt",
                ""
        };
        for (String name : maliciousNames) {
            assertThrows(IllegalArgumentException.class,
                    () -> SftpController.resolveRemoteUploadPath("/tmp/", name),
                    "应拦截非法上传文件名: " + name);
        }
    }

    @Test
    void downloadFilenameRejectsControlCharacters() {
        assertEquals("nginx.conf", SftpController.sanitizeDownloadFilename("/etc/nginx/nginx.conf"));
        assertEquals("download", SftpController.sanitizeDownloadFilename("/etc/nginx/.."));
        assertThrows(IllegalArgumentException.class,
                () -> SftpController.sanitizeDownloadFilename("/tmp/a\r\nSet-Cookie: x=1"));
    }
}
