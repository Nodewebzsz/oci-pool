package com.nodewebzsz.ociserver.service;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.pojo.request.CreateOciUserApiKeyRequest;
import com.nodewebzsz.ociserver.pojo.response.CreateOciUserApiKeyResp;
import com.oracle.bmc.identity.Identity;
import com.oracle.bmc.identity.model.ApiKey;
import com.oracle.bmc.identity.model.AuthToken;
import com.oracle.bmc.identity.model.CustomerSecretKey;
import com.oracle.bmc.identity.model.CustomerSecretKeySummary;
import com.oracle.bmc.identity.model.Policy;
import com.oracle.bmc.identity.model.User;
import com.oracle.bmc.identity.model.UserCapabilities;
import com.oracle.bmc.identity.requests.CreateAuthTokenRequest;
import com.oracle.bmc.identity.requests.CreateCustomerSecretKeyRequest;
import com.oracle.bmc.identity.requests.GetUserRequest;
import com.oracle.bmc.identity.requests.ListApiKeysRequest;
import com.oracle.bmc.identity.requests.ListAuthTokensRequest;
import com.oracle.bmc.identity.requests.ListCompartmentsRequest;
import com.oracle.bmc.identity.requests.ListCustomerSecretKeysRequest;
import com.oracle.bmc.identity.requests.ListPoliciesRequest;
import com.oracle.bmc.identity.requests.ListRegionSubscriptionsRequest;
import com.oracle.bmc.identity.requests.UploadApiKeyRequest;
import com.oracle.bmc.identity.responses.CreateAuthTokenResponse;
import com.oracle.bmc.identity.responses.CreateCustomerSecretKeyResponse;
import com.oracle.bmc.identity.responses.GetUserResponse;
import com.oracle.bmc.identity.responses.ListApiKeysResponse;
import com.oracle.bmc.identity.responses.ListAuthTokensResponse;
import com.oracle.bmc.identity.responses.ListCompartmentsResponse;
import com.oracle.bmc.identity.responses.ListCustomerSecretKeysResponse;
import com.oracle.bmc.identity.responses.ListPoliciesResponse;
import com.oracle.bmc.identity.responses.ListRegionSubscriptionsResponse;
import com.oracle.bmc.identity.responses.UploadApiKeyResponse;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.Arrays;
import java.util.Collections;
import java.util.Date;
import java.util.Map;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class OciUserCredentialsServiceTest {

    private static final String USER_ID = "ocid1.user.oc1..aaaaaaaademo";
    private TenantRepository tenantRepository;
    private Identity identity;
    private OciUserCredentialsService credentialsService;
    private OciUserApiKeyService apiKeyService;

    @BeforeEach
    void setUp() {
        tenantRepository = mock(TenantRepository.class);
        identity = mock(Identity.class);

        Tenant tenant = new Tenant();
        tenant.setId(1L);
        tenant.setCloudType(1);
        tenant.setRegion("ap-tokyo-1");
        tenant.setTenancy("ocid1.tenancy.oc1..root");
        tenant.setTenantId(USER_ID);
        when(tenantRepository.findById(1L)).thenReturn(Optional.of(tenant));
        when(identity.listRegionSubscriptions(any(ListRegionSubscriptionsRequest.class)))
                .thenReturn(ListRegionSubscriptionsResponse.builder().items(Collections.emptyList()).build());

        credentialsService = new OciUserCredentialsService(tenantRepository, t -> identity, t -> "nsdemo");
        apiKeyService = new OciUserApiKeyService(tenantRepository, t -> identity);
    }

    @Test
    void createApiKeyGeneratesRsaKeyPairAndBuildsConfigSnippet() {
        when(identity.listApiKeys(any(ListApiKeysRequest.class)))
                .thenReturn(ListApiKeysResponse.builder().items(Collections.emptyList()).build());
        when(identity.uploadApiKey(any(UploadApiKeyRequest.class)))
                .thenReturn(UploadApiKeyResponse.builder().apiKey(ApiKey.builder()
                        .keyId("k-1")
                        .fingerprint("aa:bb:cc:dd:ee:ff:00:11:22:33:44:55:66:77:88:99")
                        .lifecycleState(ApiKey.LifecycleState.Active)
                        .timeCreated(new Date())
                        .build()).build());

        CreateOciUserApiKeyRequest req = new CreateOciUserApiKeyRequest();
        req.setTenantId("1");
        req.setUserId(USER_ID);

        ApiResponse resp = apiKeyService.createUserApiKey(req);
        assertTrue(resp.isSuccess());
        CreateOciUserApiKeyResp data = (CreateOciUserApiKeyResp) resp.getData();
        assertTrue(data.isGenerated());
        assertNotNull(data.getPrivateKeyPem());
        assertTrue(data.getPrivateKeyPem().contains("BEGIN PRIVATE KEY"));
        assertTrue(data.getOciConfigSnippet().contains("fingerprint=aa:bb:cc:dd"));
        assertEquals("oci_api_key_aabbccdd.pem", data.getSuggestedFileName());

        assertThrows(IllegalArgumentException.class,
                () -> OciUserApiKeyService.validatePublicKeyPem("-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----"));
    }

    @Test
    void blocksDisablingApiKeysOnCurrentPanelUser() {
        ApiResponse resp = credentialsService.updateUserCapabilities(
                "1", USER_ID, true, false, true, true, false);
        assertFalse(resp.isSuccess());
        assertTrue(resp.getMessage().contains("禁止关闭"));
    }

    @Test
    void createsSecretKeyAndAuthTokenWithSnippets() {
        when(identity.listCustomerSecretKeys(any(ListCustomerSecretKeysRequest.class)))
                .thenReturn(ListCustomerSecretKeysResponse.builder().items(Collections.emptyList()).build());
        when(identity.createCustomerSecretKey(any(CreateCustomerSecretKeyRequest.class)))
                .thenReturn(CreateCustomerSecretKeyResponse.builder().customerSecretKey(CustomerSecretKey.builder()
                        .id("ak-123")
                        .key("sk-secret-value")
                        .displayName("backup-s3")
                        .lifecycleState(CustomerSecretKey.LifecycleState.Active)
                        .timeCreated(new Date())
                        .build()).build());

        ApiResponse s3Resp = credentialsService.createCustomerSecretKey("1", USER_ID, "backup-s3");
        assertTrue(s3Resp.isSuccess());
        @SuppressWarnings("unchecked")
        Map<String, Object> s3 = (Map<String, Object>) s3Resp.getData();
        assertEquals("ak-123", s3.get("accessKeyId"));
        assertEquals("https://nsdemo.compat.objectstorage.ap-tokyo-1.oraclecloud.com", s3.get("s3Endpoint"));
        assertTrue(String.valueOf(s3.get("rcloneConfigSnippet")).contains("access_key_id = ak-123"));

        when(identity.listAuthTokens(any(ListAuthTokensRequest.class)))
                .thenReturn(ListAuthTokensResponse.builder().items(Collections.emptyList()).build());
        when(identity.createAuthToken(any(CreateAuthTokenRequest.class)))
                .thenReturn(CreateAuthTokenResponse.builder().authToken(AuthToken.builder()
                        .id("tok-1")
                        .description("ocir-push")
                        .token("plain-auth-token")
                        .lifecycleState(AuthToken.LifecycleState.Active)
                        .timeCreated(new Date())
                        .build()).build());

        ApiResponse tokResp = credentialsService.createAuthToken("1", USER_ID, "ocir-push");
        assertTrue(tokResp.isSuccess());
        @SuppressWarnings("unchecked")
        Map<String, Object> tok = (Map<String, Object>) tokResp.getData();
        assertEquals("ap-tokyo-1.ocir.io", tok.get("ocirHost"));
        assertEquals("plain-auth-token", tok.get("token"));
    }

    @Test
    void policiesAuditClassifiesHighMediumAndLowStatements() {
        assertEquals("HIGH", OciUserCredentialsService.classifyStatementRisk("Allow group Admins to manage all-resources in tenancy"));
        assertEquals("MEDIUM", OciUserCredentialsService.classifyStatementRisk("Allow group Ops to manage instances in tenancy"));
        assertEquals("LOW", OciUserCredentialsService.classifyStatementRisk("Allow group Readers to inspect instances in compartment dev"));

        when(identity.listCompartments(any(ListCompartmentsRequest.class)))
                .thenReturn(ListCompartmentsResponse.builder().items(Collections.emptyList()).build());
        when(identity.listPolicies(any(ListPoliciesRequest.class)))
                .thenReturn(ListPoliciesResponse.builder().items(Collections.singletonList(
                        Policy.builder()
                                .id("ocid1.policy.oc1..1")
                                .name("Tenant-Admin-Policy")
                                .compartmentId("ocid1.tenancy.oc1..root")
                                .lifecycleState(Policy.LifecycleState.Active)
                                .statements(Arrays.asList(
                                        "Allow group Admins to manage all-resources in tenancy",
                                        "Allow group Readers to inspect instances in compartment dev"
                                ))
                                .build()
                )).build());

        ApiResponse resp = credentialsService.listPoliciesAudit("1");
        assertTrue(resp.isSuccess());
        @SuppressWarnings("unchecked")
        Map<String, Object> data = (Map<String, Object>) resp.getData();
        assertEquals(1, data.get("totalPolicies"));
        assertEquals(2, data.get("totalStatements"));
        assertEquals(1, data.get("highRiskCount"));
    }

    @Test
    void getUserCredentialsSummaryReturnsCapabilitiesAndCounts() {
        when(identity.listCustomerSecretKeys(any(ListCustomerSecretKeysRequest.class)))
                .thenReturn(ListCustomerSecretKeysResponse.builder().items(Collections.singletonList(
                        CustomerSecretKeySummary.builder().id("ak-1").displayName("k1").build()
                )).build());
        when(identity.listAuthTokens(any(ListAuthTokensRequest.class)))
                .thenReturn(ListAuthTokensResponse.builder().items(Collections.emptyList()).build());
        when(identity.getUser(any(GetUserRequest.class)))
                .thenReturn(GetUserResponse.builder().user(User.builder()
                        .id(USER_ID)
                        .name("admin@example.com")
                        .capabilities(UserCapabilities.builder()
                                .canUseApiKeys(true)
                                .canUseAuthTokens(true)
                                .canUseConsolePassword(true)
                                .canUseCustomerSecretKeys(true)
                                .canUseSmtpCredentials(false)
                                .build())
                        .build()).build());

        ApiResponse resp = credentialsService.getUserCredentialsSummary("1", USER_ID);
        assertTrue(resp.isSuccess());
        @SuppressWarnings("unchecked")
        Map<String, Object> data = (Map<String, Object>) resp.getData();
        assertEquals(true, data.get("currentPanelUser"));
        assertEquals("nsdemo", data.get("objectStorageNamespace"));
    }
}
