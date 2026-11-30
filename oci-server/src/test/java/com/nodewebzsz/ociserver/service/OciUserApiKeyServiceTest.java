package com.nodewebzsz.ociserver.service;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ociserver.pojo.response.OciUserApiKeyResp;
import com.oracle.bmc.identity.Identity;
import com.oracle.bmc.identity.model.ApiKey;
import com.oracle.bmc.identity.requests.DeleteApiKeyRequest;
import com.oracle.bmc.identity.requests.ListApiKeysRequest;
import com.oracle.bmc.identity.responses.DeleteApiKeyResponse;
import com.oracle.bmc.identity.responses.ListApiKeysResponse;
import org.junit.jupiter.api.Test;

import java.util.Arrays;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

class OciUserApiKeyServiceTest {

    private static final String USER_OCID = "ocid1.user.oc1..aaaaaaaademouser123";
    private static final String PANEL_FP = "aa:bb:cc:dd:ee:ff:00:11:22:33:44:55:66:77:88:99";
    private static final String OTHER_FP = "11:22:33:44:55:66:77:88:99:aa:bb:cc:dd:ee:ff:00";

    private Tenant sampleTenant() {
        Tenant t = new Tenant();
        t.setId(100L);
        t.setParenId(0L);
        t.setTenancy("ocid1.tenancy.oc1..demo");
        t.setTenantId(USER_OCID);
        t.setFingerprint(PANEL_FP.toUpperCase());
        return t;
    }

    @Test
    void listsKeysMarksCurrentPanelKeyFirstAndProtectsIt() {
        Tenant tenant = sampleTenant();
        TenantRepository repo = mock(TenantRepository.class);
        when(repo.findById(100L)).thenReturn(Optional.of(tenant));
        when(repo.findByTenancy("ocid1.tenancy.oc1..demo")).thenReturn(Collections.singletonList(tenant));

        Identity identity = mock(Identity.class);
        ApiKey other = ApiKey.builder()
                .keyId("k-other")
                .userId(USER_OCID)
                .fingerprint(OTHER_FP)
                .lifecycleState(ApiKey.LifecycleState.Active)
                .timeCreated(new Date(2000000L))
                .build();
        ApiKey current = ApiKey.builder()
                .keyId("k-current")
                .userId(USER_OCID)
                .fingerprint(PANEL_FP)
                .lifecycleState(ApiKey.LifecycleState.Active)
                .timeCreated(new Date(1000000L))
                .build();
        when(identity.listApiKeys(any(ListApiKeysRequest.class)))
                .thenReturn(ListApiKeysResponse.builder().items(Arrays.asList(other, current)).build());

        OciUserApiKeyService service = new OciUserApiKeyService(repo, t -> identity);
        List<OciUserApiKeyResp> keys = service.listApiKeys(100L, USER_OCID);

        assertEquals(2, keys.size());
        assertEquals(PANEL_FP, keys.get(0).getFingerprint());
        assertTrue(keys.get(0).isCurrentPanelKey());
        assertFalse(keys.get(0).isDeletable());
        assertNotNull(keys.get(0).getProtectedReason());

        assertEquals(OTHER_FP, keys.get(1).getFingerprint());
        assertFalse(keys.get(1).isCurrentPanelKey());
        assertTrue(keys.get(1).isDeletable());
    }

    @Test
    void blocksDeletingCurrentPanelKeyAndAllowsOtherKey() {
        Tenant tenant = sampleTenant();
        TenantRepository repo = mock(TenantRepository.class);
        when(repo.findById(100L)).thenReturn(Optional.of(tenant));
        when(repo.findByTenancy("ocid1.tenancy.oc1..demo")).thenReturn(Collections.singletonList(tenant));

        Identity identity = mock(Identity.class);
        when(identity.deleteApiKey(any(DeleteApiKeyRequest.class)))
                .thenReturn(DeleteApiKeyResponse.builder().build());

        OciUserApiKeyService service = new OciUserApiKeyService(repo, t -> identity);

        IllegalArgumentException ex = assertThrows(IllegalArgumentException.class,
                () -> service.deleteApiKey(100L, USER_OCID, PANEL_FP));
        assertTrue(ex.getMessage().contains("禁止吊销"));
        verify(identity, never()).deleteApiKey(any());

        assertDoesNotThrow(() -> service.deleteApiKey(100L, USER_OCID, OTHER_FP));
        verify(identity, times(1)).deleteApiKey(argThat(req ->
                USER_OCID.equals(req.getUserId()) && OTHER_FP.equals(req.getFingerprint())));
    }

    @Test
    void validatesUserIdAndFingerprintFormat() {
        assertThrows(IllegalArgumentException.class, () -> OciUserApiKeyService.validateUserId("invalid-user"));
        assertThrows(IllegalArgumentException.class, () -> OciUserApiKeyService.validateFingerprint("not-a-fp"));
        assertEquals(PANEL_FP, OciUserApiKeyService.validateFingerprint(PANEL_FP.toUpperCase()));
    }
}
