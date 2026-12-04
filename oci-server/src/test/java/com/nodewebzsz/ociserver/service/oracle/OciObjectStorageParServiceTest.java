package com.nodewebzsz.ociserver.service.oracle;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.oracle.bmc.auth.SimpleAuthenticationDetailsProvider;
import com.oracle.bmc.objectstorage.ObjectStorage;
import com.oracle.bmc.objectstorage.model.Bucket;
import com.oracle.bmc.objectstorage.model.CreatePreauthenticatedRequestDetails;
import com.oracle.bmc.objectstorage.model.PreauthenticatedRequest;
import com.oracle.bmc.objectstorage.model.PreauthenticatedRequestSummary;
import com.oracle.bmc.objectstorage.model.UpdateBucketDetails;
import com.oracle.bmc.objectstorage.requests.CreatePreauthenticatedRequestRequest;
import com.oracle.bmc.objectstorage.requests.DeletePreauthenticatedRequestRequest;
import com.oracle.bmc.objectstorage.requests.GetBucketRequest;
import com.oracle.bmc.objectstorage.requests.ListPreauthenticatedRequestsRequest;
import com.oracle.bmc.objectstorage.requests.UpdateBucketRequest;
import com.oracle.bmc.objectstorage.responses.CreatePreauthenticatedRequestResponse;
import com.oracle.bmc.objectstorage.responses.GetBucketResponse;
import com.oracle.bmc.objectstorage.responses.ListPreauthenticatedRequestsResponse;
import com.oracle.bmc.objectstorage.responses.UpdateBucketResponse;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

import java.util.Arrays;
import java.util.Date;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class OciObjectStorageParServiceTest {

    private TenantRepository tenantRepository;
    private ObjectStorage objectStorage;
    private OciObjectStorageParService service;

    @BeforeEach
    void setUp() {
        tenantRepository = mock(TenantRepository.class);
        objectStorage = mock(ObjectStorage.class);
        Tenant tenant = new Tenant();
        tenant.setId(1L);
        tenant.setCloudType(1);
        tenant.setRegion("ap-tokyo-1");
        when(tenantRepository.findById(1L)).thenReturn(Optional.of(tenant));
        when(objectStorage.getEndpoint()).thenReturn("https://objectstorage.ap-tokyo-1.oraclecloud.com");

        service = new OciObjectStorageParService(
                tenantRepository,
                t -> mock(SimpleAuthenticationDetailsProvider.class),
                p -> objectStorage
        );
    }

    @Test
    void getBucketDetailsReturnsSerializedFieldsAndFreeLimit() {
        Bucket bucket = Bucket.builder()
                .id("ocid1.bucket.oc1..test")
                .name("demo-bucket")
                .namespace("ns123")
                .publicAccessType(Bucket.PublicAccessType.ObjectRead)
                .storageTier(Bucket.StorageTier.Standard)
                .versioning(Bucket.Versioning.Enabled)
                .autoTiering(Bucket.AutoTiering.InfrequentAccess)
                .approximateCount(42L)
                .approximateSize(1048576L)
                .objectEventsEnabled(true)
                .isReadOnly(false)
                .timeCreated(new Date(1700000000000L))
                .build();
        when(objectStorage.getBucket(any(GetBucketRequest.class)))
                .thenReturn(GetBucketResponse.builder().bucket(bucket).build());

        Map<String, Object> result = service.getBucketDetails(1L, "ns123", "demo-bucket");

        assertEquals("demo-bucket", result.get("name"));
        assertEquals("ObjectRead", result.get("publicAccessType"));
        assertEquals("Enabled", result.get("versioning"));
        assertEquals("InfrequentAccess", result.get("autoTiering"));
        assertEquals(42L, result.get("approximateCount"));
        assertEquals(OciObjectStorageParService.FREE_OBJECT_STORAGE_BYTES, result.get("freeLimitBytes"));
    }

    @Test
    void updateBucketValidatesInputsAndSendsTypedEnums() {
        assertThrows(IllegalArgumentException.class,
                () -> service.updateBucket(1L, "ns123", "demo-bucket", null, null, null));
        assertThrows(IllegalArgumentException.class,
                () -> service.updateBucket(1L, "ns123", "demo-bucket", "InvalidType", null, null));

        Bucket updated = Bucket.builder()
                .name("demo-bucket")
                .namespace("ns123")
                .publicAccessType(Bucket.PublicAccessType.NoPublicAccess)
                .versioning(Bucket.Versioning.Suspended)
                .autoTiering(Bucket.AutoTiering.Disabled)
                .build();
        when(objectStorage.updateBucket(any(UpdateBucketRequest.class)))
                .thenReturn(UpdateBucketResponse.builder().bucket(updated).build());

        Map<String, Object> result = service.updateBucket(
                1L, "ns123", "demo-bucket", "NoPublicAccess", "Suspended", "Disabled");

        ArgumentCaptor<UpdateBucketRequest> captor = ArgumentCaptor.forClass(UpdateBucketRequest.class);
        verify(objectStorage).updateBucket(captor.capture());
        UpdateBucketDetails details = captor.getValue().getUpdateBucketDetails();
        assertEquals(UpdateBucketDetails.PublicAccessType.NoPublicAccess, details.getPublicAccessType());
        assertEquals(UpdateBucketDetails.Versioning.Suspended, details.getVersioning());
        assertEquals(Bucket.AutoTiering.Disabled, details.getAutoTiering());
        assertEquals("Suspended", result.get("versioning"));
    }

    @Test
    void updateBucketInvalidatesAllPagesAndOpenApiOnlyAfterSuccess() throws Exception {
        OciApiCacheManager previous = OciApiCacheManager.global();
        OciApiCacheManager manager = new OciApiCacheManager();
        OciApiCacheManager.setGlobal(manager);
        try {
            OciCacheDomain domain = OciCacheDomain.OBJECT_STORAGE;
            List<OciCacheKey> target = Arrays.asList(
                    OciCacheKey.ofRegion(domain, "tid:1", "ap-tokyo-1", "buckets:100:"),
                    OciCacheKey.ofRegion(domain, "tid:1", "ap-tokyo-1", "buckets:100:next"),
                    OciCacheKey.ofRegion(domain, "tid:1", "ap-tokyo-1", "openapi-buckets")
            );
            OciCacheKey otherRegion = OciCacheKey.ofRegion(domain, "tid:1", "ap-osaka-1", "openapi-buckets");
            for (OciCacheKey key : target) {
                manager.getOrLoad(domain, key, false, () -> "warm", null);
            }
            manager.getOrLoad(domain, otherRegion, false, () -> "warm", null);
            when(objectStorage.updateBucket(any(UpdateBucketRequest.class)))
                    .thenThrow(new IllegalStateException("OCI rejected update"))
                    .thenReturn(UpdateBucketResponse.builder()
                            .bucket(Bucket.builder().name("demo-bucket").namespace("ns123").build())
                            .build());

            assertThrows(IllegalStateException.class,
                    () -> service.updateBucket(1L, "ns123", "demo-bucket", "NoPublicAccess", null, null));
            for (OciCacheKey key : target) {
                assertTrue(manager.getOrLoad(domain, key, false, () -> "unexpected", null).isCached());
            }
            service.updateBucket(1L, "ns123", "demo-bucket", "NoPublicAccess", null, null);
            for (OciCacheKey key : target) {
                assertFalse(manager.getOrLoad(domain, key, false, () -> "updated", null).isCached(), key.toString());
            }
            assertTrue(manager.getOrLoad(domain, otherRegion, false, () -> "unexpected", null).isCached());
        } finally {
            OciApiCacheManager.setGlobal(previous);
        }
    }

    @Test
    void listPreauthenticatedRequestsSortsNewestFirstAndCountsExpired() {
        long now = System.currentTimeMillis();
        PreauthenticatedRequestSummary expired = PreauthenticatedRequestSummary.builder()
                .id("par-old")
                .name("old-par")
                .accessType(PreauthenticatedRequestSummary.AccessType.ObjectRead)
                .objectName("a.txt")
                .timeCreated(new Date(now - 7200_000L))
                .timeExpires(new Date(now - 3600_000L))
                .build();
        PreauthenticatedRequestSummary active = PreauthenticatedRequestSummary.builder()
                .id("par-new")
                .name("new-par")
                .accessType(PreauthenticatedRequestSummary.AccessType.AnyObjectRead)
                .bucketListingAction(PreauthenticatedRequest.BucketListingAction.ListObjects)
                .timeCreated(new Date(now - 60_000L))
                .timeExpires(new Date(now + 3600_000L))
                .build();
        when(objectStorage.listPreauthenticatedRequests(any(ListPreauthenticatedRequestsRequest.class)))
                .thenReturn(ListPreauthenticatedRequestsResponse.builder()
                        .items(Arrays.asList(expired, active))
                        .build());

        Map<String, Object> result = service.listPreauthenticatedRequests(1L, "ns123", "demo-bucket", null);

        assertEquals(2, result.get("totalCount"));
        assertEquals(1, result.get("activeCount"));
        assertEquals(1, result.get("expiredCount"));
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> items = (List<Map<String, Object>>) result.get("items");
        assertEquals("par-new", items.get(0).get("id"));
        assertFalse((Boolean) items.get(0).get("expired"));
        assertTrue((Boolean) items.get(1).get("expired"));
    }

    @Test
    void createAndDeletePreauthenticatedRequestEnforceValidationAndResolveUrl() {
        assertThrows(IllegalArgumentException.class, () -> service.createPreauthenticatedRequest(
                1L, "ns123", "demo-bucket", "bad", "ObjectRead", null, null, 3600L, null));
        assertThrows(IllegalArgumentException.class, () -> service.createPreauthenticatedRequest(
                1L, "ns123", "demo-bucket", "bad-ttl", "AnyObjectRead", null, "Deny", 10L, null));

        PreauthenticatedRequest created = PreauthenticatedRequest.builder()
                .id("par-1")
                .name("share-all")
                .accessType(PreauthenticatedRequest.AccessType.AnyObjectRead)
                .bucketListingAction(PreauthenticatedRequest.BucketListingAction.ListObjects)
                .accessUri("/p/secret-token/n/ns123/b/demo-bucket/o/")
                .timeCreated(new Date())
                .timeExpires(new Date(System.currentTimeMillis() + 3600_000L))
                .build();
        when(objectStorage.createPreauthenticatedRequest(any(CreatePreauthenticatedRequestRequest.class)))
                .thenReturn(CreatePreauthenticatedRequestResponse.builder()
                        .preauthenticatedRequest(created)
                        .build());

        Map<String, Object> result = service.createPreauthenticatedRequest(
                1L, "ns123", "demo-bucket", "share-all", "AnyObjectRead", null, "ListObjects", 3600L, null);

        assertEquals("https://objectstorage.ap-tokyo-1.oraclecloud.com/p/secret-token/n/ns123/b/demo-bucket/o/",
                result.get("fullUrl"));

        ArgumentCaptor<CreatePreauthenticatedRequestRequest> createCaptor =
                ArgumentCaptor.forClass(CreatePreauthenticatedRequestRequest.class);
        verify(objectStorage).createPreauthenticatedRequest(createCaptor.capture());
        assertEquals(CreatePreauthenticatedRequestDetails.AccessType.AnyObjectRead,
                createCaptor.getValue().getCreatePreauthenticatedRequestDetails().getAccessType());

        service.deletePreauthenticatedRequest(1L, "ns123", "demo-bucket", "par-1");
        verify(objectStorage).deletePreauthenticatedRequest(any(DeletePreauthenticatedRequestRequest.class));
    }
}
