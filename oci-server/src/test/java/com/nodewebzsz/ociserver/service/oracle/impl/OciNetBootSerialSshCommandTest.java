package com.nodewebzsz.ociserver.service.oracle.impl;

import org.junit.jupiter.api.Test;

import java.util.List;

import static org.junit.jupiter.api.Assertions.*;

class OciNetBootSerialSshCommandTest {

    @Test
    void buildsParameterizedSshCommandWithoutShellWrapper() {
        List<String> cmd = OciNetBootServiceImpl.buildSerialSshCommand(
                "/tmp/oci-key/id_rsa",
                "ocid1.instanceconsoleconnection.oc1.ap-tokyo-1.abc123",
                "instance-console.ap-tokyo-1.oci.oraclecloud.com",
                "ocid1.instance.oc1.ap-tokyo-1.xyz789"
        );

        assertEquals("ssh", cmd.get(0));
        assertFalse(cmd.contains("/bin/bash"));
        assertTrue(cmd.contains("--"));
        assertEquals("ocid1.instance.oc1.ap-tokyo-1.xyz789", cmd.get(cmd.size() - 1));
        assertTrue(cmd.stream().anyMatch(arg -> arg.startsWith("ProxyCommand=ssh -i '/tmp/oci-key/id_rsa'")));
    }

    @Test
    void rejectsShellAndOptionInjectionInSerialSshParameters() {
        assertThrows(IllegalArgumentException.class, () -> OciNetBootServiceImpl.buildSerialSshCommand(
                "-oProxyCommand=id",
                "ocid1.instanceconsoleconnection.oc1.test",
                "instance-console.us-ashburn-1.oci.oraclecloud.com",
                "ocid1.instance.oc1.test"
        ));

        assertThrows(IllegalArgumentException.class, () -> OciNetBootServiceImpl.buildSerialSshCommand(
                "/tmp/id_rsa",
                "ocid1.conn;id",
                "instance-console.us-ashburn-1.oci.oraclecloud.com",
                "ocid1.instance.oc1.test"
        ));

        assertThrows(IllegalArgumentException.class, () -> OciNetBootServiceImpl.buildSerialSshCommand(
                "/tmp/id_rsa",
                "ocid1.conn",
                "host.oraclecloud.com'$(id)'",
                "ocid1.instance.oc1.test"
        ));

        assertThrows(IllegalArgumentException.class, () -> OciNetBootServiceImpl.buildSerialSshCommand(
                "/tmp/id_rsa",
                "ocid1.conn",
                "instance-console.us-ashburn-1.oci.oraclecloud.com",
                "ocid1.instance;whoami"
        ));
    }
}
