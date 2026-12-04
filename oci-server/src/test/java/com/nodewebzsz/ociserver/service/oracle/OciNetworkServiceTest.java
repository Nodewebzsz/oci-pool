package com.nodewebzsz.ociserver.service.oracle;

import java.util.Queue;
import java.util.ArrayDeque;
import org.springframework.test.util.ReflectionTestUtils;
import com.oracle.bmc.core.responses.GetPublicIpResponse;
import com.oracle.bmc.core.requests.GetPublicIpRequest;
import com.nodewebzsz.ociserver.service.cache.OciMutationMonitor;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ociserver.service.permissions.OciPermissionDeniedException;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.oracle.bmc.Region;
import com.oracle.bmc.auth.SimpleAuthenticationDetailsProvider;
import com.oracle.bmc.core.VirtualNetwork;
import com.oracle.bmc.core.model.InternetGateway;
import com.oracle.bmc.core.model.PublicIp;
import com.oracle.bmc.core.model.RouteTable;
import com.oracle.bmc.core.model.SecurityList;
import com.oracle.bmc.core.model.Subnet;
import com.oracle.bmc.core.model.Vcn;
import com.oracle.bmc.core.requests.CreateInternetGatewayRequest;
import com.oracle.bmc.core.requests.CreatePublicIpRequest;
import com.oracle.bmc.core.requests.CreateSubnetRequest;
import com.oracle.bmc.core.requests.CreateVcnRequest;
import com.oracle.bmc.core.requests.DeletePublicIpRequest;
import com.oracle.bmc.core.requests.GetSecurityListRequest;
import com.oracle.bmc.core.requests.GetVcnRequest;
import com.oracle.bmc.core.requests.ListDhcpOptionsRequest;
import com.oracle.bmc.core.requests.ListInternetGatewaysRequest;
import com.oracle.bmc.core.requests.ListNatGatewaysRequest;
import com.oracle.bmc.core.requests.ListNetworkSecurityGroupsRequest;
import com.oracle.bmc.core.requests.ListPublicIpsRequest;
import com.oracle.bmc.core.requests.ListRouteTablesRequest;
import com.oracle.bmc.core.requests.ListSecurityListsRequest;
import com.oracle.bmc.core.requests.ListServiceGatewaysRequest;
import com.oracle.bmc.core.requests.ListSubnetsRequest;
import com.oracle.bmc.core.requests.ListVcnsRequest;
import com.oracle.bmc.core.requests.UpdatePublicIpRequest;
import com.oracle.bmc.core.requests.UpdateRouteTableRequest;
import com.oracle.bmc.core.requests.UpdateSecurityListRequest;
import com.oracle.bmc.core.responses.CreateInternetGatewayResponse;
import com.oracle.bmc.core.responses.CreatePublicIpResponse;
import com.oracle.bmc.core.responses.CreateSubnetResponse;
import com.oracle.bmc.core.responses.CreateVcnResponse;
import com.oracle.bmc.core.responses.GetSecurityListResponse;
import com.oracle.bmc.core.responses.GetVcnResponse;
import com.oracle.bmc.core.responses.ListDhcpOptionsResponse;
import com.oracle.bmc.core.responses.ListInternetGatewaysResponse;
import com.oracle.bmc.core.responses.ListNatGatewaysResponse;
import com.oracle.bmc.core.responses.ListNetworkSecurityGroupsResponse;
import com.oracle.bmc.core.responses.ListPublicIpsResponse;
import com.oracle.bmc.core.responses.ListRouteTablesResponse;
import com.oracle.bmc.core.responses.ListSecurityListsResponse;
import com.oracle.bmc.core.responses.ListServiceGatewaysResponse;
import com.oracle.bmc.core.responses.ListSubnetsResponse;
import com.oracle.bmc.core.responses.ListVcnsResponse;
import com.oracle.bmc.core.responses.UpdatePublicIpResponse;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class OciNetworkServiceTest {

    private TenantRepository tenantRepository;
    private VirtualNetwork vcnClient;
    private SimpleAuthenticationDetailsProvider provider;
    private OciNetworkService service;
    private Tenant tenant;

    @BeforeEach
    void setUp() {
        tenantRepository = mock(TenantRepository.class);
        vcnClient = mock(VirtualNetwork.class);
        provider = mock(SimpleAuthenticationDetailsProvider.class);

        when(provider.getTenantId()).thenReturn("ocid1.tenancy.oc1..root");
        when(provider.getRegion()).thenReturn(Region.US_SANJOSE_1);

        tenant = new Tenant();
        tenant.setId(9L);
        tenant.setCloudType(1);
        tenant.setTenancyName("sjc-prod");
        tenant.setRegion("us-sanjose-1");
        when(tenantRepository.findById(9L)).thenReturn(Optional.of(tenant));

        service = new OciNetworkService(
                tenantRepository,
                t -> provider,
                p -> vcnClient,
                (t, root) -> Collections.singletonList(root)
        );
    }

    @Test
    void pendingReservedIpUpdateStopsCachingTheAffectedRegionUntilAssignmentIsObserved() throws Exception {
        OciApiCacheManager previous = OciApiCacheManager.global();
        OciApiCacheManager manager = new OciApiCacheManager();
        OciApiCacheManager.setGlobal(manager);
        Queue<Runnable> checks = new ArrayDeque<>();
        OciMutationMonitor monitor = new OciMutationMonitor((check, delay) -> checks.add(check));
        ReflectionTestUtils.setField(service, "mutationMonitor", monitor);
        try {
            OciCacheDomain domain = OciCacheDomain.VNIC;
            OciCacheKey key = OciCacheKey.ofRegion(domain, "tid:9", "us-sanjose-1", "instance");
            OciCacheKey other = OciCacheKey.ofRegion(domain, "tid:9", "us-ashburn-1", "instance");
            manager.getOrLoad(domain, key, false, () -> "before", null);
            manager.getOrLoad(domain, other, false, () -> "other region", null);
            when(vcnClient.updatePublicIp(any(UpdatePublicIpRequest.class)))
                    .thenThrow(new IllegalStateException("update rejected"))
                    .thenReturn(UpdatePublicIpResponse.builder().publicIp(PublicIp.builder().id("public-ip")
                            .lifecycleState(PublicIp.LifecycleState.Assigning).build()).build());
            when(vcnClient.getPublicIp(any(GetPublicIpRequest.class)))
                    .thenReturn(GetPublicIpResponse.builder().publicIp(PublicIp.builder().id("public-ip")
                            .privateIpId("old-ip").lifecycleState(PublicIp.LifecycleState.Assigned).build()).build(),
                            GetPublicIpResponse.builder().publicIp(PublicIp.builder().id("public-ip")
                                    .privateIpId("new-ip").lifecycleState(PublicIp.LifecycleState.Assigned).build()).build());

            assertThrows(IllegalStateException.class,
                    () -> service.updateReservedPublicIp(9L, "public-ip", null, "new-ip", false));
            assertEquals("before", manager.getOrLoad(domain, key, false, () -> "unexpected", null).getValue());
            service.updateReservedPublicIp(9L, "public-ip", null, "new-ip", false);
            checks.remove().run();
            manager.getOrLoad(domain, key, false, () -> "still old", null);
            assertEquals("still pending", manager.getOrLoad(domain, key, false, () -> "still pending", null).getValue());
            checks.remove().run();
            assertEquals("after", manager.getOrLoad(domain, key, false, () -> "after", null).getValue());
            assertEquals("after", manager.getOrLoad(domain, key, false, () -> "unexpected", null).getValue());
            assertEquals("other region", manager.getOrLoad(domain, other, false, () -> "unexpected", null).getValue());
        } finally {
            monitor.close();
            OciApiCacheManager.setGlobal(previous);
        }
    }

    @Test
    @SuppressWarnings("unchecked")
    void overviewAndVcnDetailAggregateNetworkResources() {
        Vcn vcn = Vcn.builder()
                .id("ocid1.vcn.oc1..vcn1")
                .displayName("prod-vcn")
                .compartmentId("ocid1.tenancy.oc1..root")
                .cidrBlock("10.0.0.0/16")
                .cidrBlocks(Collections.singletonList("10.0.0.0/16"))
                .defaultRouteTableId("ocid1.routetable.oc1..rt1")
                .defaultSecurityListId("ocid1.securitylist.oc1..sl1")
                .lifecycleState(Vcn.LifecycleState.Available)
                .timeCreated(new Date())
                .build();
        Subnet sub = Subnet.builder()
                .id("ocid1.subnet.oc1..sub1")
                .vcnId(vcn.getId())
                .compartmentId("ocid1.tenancy.oc1..root")
                .displayName("public-subnet")
                .cidrBlock("10.0.0.0/24")
                .prohibitPublicIpOnVnic(false)
                .routeTableId("ocid1.routetable.oc1..rt1")
                .securityListIds(Collections.singletonList("ocid1.securitylist.oc1..sl1"))
                .lifecycleState(Subnet.LifecycleState.Available)
                .build();
        RouteTable rt = RouteTable.builder()
                .id("ocid1.routetable.oc1..rt1")
                .displayName("default-rt")
                .lifecycleState(RouteTable.LifecycleState.Available)
                .routeRules(Collections.emptyList())
                .build();
        SecurityList sl = SecurityList.builder()
                .id("ocid1.securitylist.oc1..sl1")
                .displayName("default-sl")
                .lifecycleState(SecurityList.LifecycleState.Available)
                .ingressSecurityRules(Collections.emptyList())
                .egressSecurityRules(Collections.emptyList())
                .build();
        PublicIp ip = PublicIp.builder()
                .id("ocid1.publicip.oc1..ip1")
                .displayName("edge-ip")
                .ipAddress("129.146.10.20")
                .lifetime(PublicIp.Lifetime.Reserved)
                .scope(PublicIp.Scope.Region)
                .lifecycleState(PublicIp.LifecycleState.Available)
                .build();

        when(vcnClient.listVcns(any(ListVcnsRequest.class)))
                .thenReturn(ListVcnsResponse.builder().items(Collections.singletonList(vcn)).build());
        when(vcnClient.getVcn(any(GetVcnRequest.class)))
                .thenReturn(GetVcnResponse.builder().vcn(vcn).build());
        when(vcnClient.listSubnets(any(ListSubnetsRequest.class)))
                .thenThrow(new IllegalStateException("timed out"))
                .thenReturn(ListSubnetsResponse.builder().items(Collections.singletonList(sub)).build());
        when(vcnClient.listRouteTables(any(ListRouteTablesRequest.class)))
                .thenReturn(ListRouteTablesResponse.builder().items(Collections.singletonList(rt)).build());
        when(vcnClient.listSecurityLists(any(ListSecurityListsRequest.class)))
                .thenReturn(ListSecurityListsResponse.builder().items(Collections.singletonList(sl)).build());
        when(vcnClient.listInternetGateways(any(ListInternetGatewaysRequest.class)))
                .thenReturn(ListInternetGatewaysResponse.builder().items(Collections.emptyList()).build());
        when(vcnClient.listNatGateways(any(ListNatGatewaysRequest.class)))
                .thenReturn(ListNatGatewaysResponse.builder().items(Collections.emptyList()).build());
        when(vcnClient.listServiceGateways(any(ListServiceGatewaysRequest.class)))
                .thenReturn(ListServiceGatewaysResponse.builder().items(Collections.emptyList()).build());
        when(vcnClient.listNetworkSecurityGroups(any(ListNetworkSecurityGroupsRequest.class)))
                .thenReturn(ListNetworkSecurityGroupsResponse.builder().items(Collections.emptyList()).build());
        when(vcnClient.listDhcpOptions(any(ListDhcpOptionsRequest.class)))
                .thenReturn(ListDhcpOptionsResponse.builder().items(Collections.emptyList()).build());
        when(vcnClient.listPublicIps(any(ListPublicIpsRequest.class)))
                .thenReturn(ListPublicIpsResponse.builder().items(Collections.singletonList(ip)).build());

        Map<String, Object> partial = service.getOverview(9L, true);
        assertEquals(true, partial.get("partial"));
        assertEquals(false, partial.get("cached"));

        Map<String, Object> overview = service.getOverview(9L);
        Map<String, Object> summary = (Map<String, Object>) overview.get("summary");
        ((Map<String, Object>) service.getOverview(9L).get("summary")).clear();
        assertEquals(true, service.getOverview(9L).get("cached"));
        assertEquals(1, summary.get("vcnCount"));
        assertEquals(1, summary.get("subnetCount"));
        assertEquals(1, summary.get("publicIpCount"));

        when(vcnClient.listSubnets(any(ListSubnetsRequest.class)))
                .thenThrow(new IllegalStateException("detail timed out"))
                .thenReturn(ListSubnetsResponse.builder().items(Collections.singletonList(sub)).build());
        Map<String, Object> incompleteDetail = service.getVcnDetail(9L, vcn.getId(), null, true);
        assertEquals(true, incompleteDetail.get("partial"));
        assertEquals(false, incompleteDetail.get("cached"));
        Map<String, Object> detail = service.getVcnDetail(9L, vcn.getId(), null);
        assertEquals(false, detail.get("cached"));
        List<Map<String, Object>> subnets = (List<Map<String, Object>>) detail.get("subnets");
        assertEquals(1, subnets.size());
        assertEquals("PUBLIC", subnets.get(0).get("accessType"));
        assertEquals("default-rt", subnets.get(0).get("routeTableName"));
    }

    @Test
    void quickSetupCreateVcnSecurityListAndPublicIpCrudAndPermissions() {
        Vcn createdVcn = Vcn.builder()
                .id("ocid1.vcn.oc1..new1")
                .displayName("quick-vcn")
                .cidrBlock("10.10.0.0/16")
                .defaultRouteTableId("ocid1.routetable.oc1..rt-new")
                .defaultSecurityListId("ocid1.securitylist.oc1..sl-new")
                .build();
        InternetGateway igw = InternetGateway.builder().id("ocid1.internetgateway.oc1..igw1").build();
        when(vcnClient.createVcn(any(CreateVcnRequest.class)))
                .thenReturn(CreateVcnResponse.builder().vcn(createdVcn).build());
        when(vcnClient.createInternetGateway(any(CreateInternetGatewayRequest.class)))
                .thenReturn(CreateInternetGatewayResponse.builder().internetGateway(igw).build());
        when(vcnClient.createSubnet(any(CreateSubnetRequest.class)))
                .thenReturn(CreateSubnetResponse.builder().subnet(Subnet.builder().id("sub1").build()).build());

        Map<String, Object> vcnResp = service.createVcn(9L, "quick-vcn", "10.10.0.0/16", "quickvcn", false, true);
        assertEquals("ocid1.vcn.oc1..new1", vcnResp.get("id"));
        verify(vcnClient).createInternetGateway(any(CreateInternetGatewayRequest.class));
        verify(vcnClient).updateRouteTable(any(UpdateRouteTableRequest.class));
        verify(vcnClient).createSubnet(any(CreateSubnetRequest.class));

        // Security List ingress rule mutation
        SecurityList sl = SecurityList.builder()
                .id("ocid1.securitylist.oc1..sl-new")
                .ingressSecurityRules(Collections.emptyList())
                .egressSecurityRules(Collections.emptyList())
                .build();
        when(vcnClient.getSecurityList(any(GetSecurityListRequest.class)))
                .thenReturn(GetSecurityListResponse.builder().securityList(sl).build());
        service.mutateSecurityListRule(9L, sl.getId(), "ingress", "add", "0.0.0.0/0", "TCP", 443, 443, false, "HTTPS", null);
        ArgumentCaptor<UpdateSecurityListRequest> slCaptor = ArgumentCaptor.forClass(UpdateSecurityListRequest.class);
        verify(vcnClient).updateSecurityList(slCaptor.capture());
        assertEquals(1, slCaptor.getValue().getUpdateSecurityListDetails().getIngressSecurityRules().size());

        // Reserved Public IP CRUD
        PublicIp createdIp = PublicIp.builder()
                .id("ocid1.publicip.oc1..r1")
                .displayName("web-eip")
                .ipAddress("150.136.1.2")
                .lifetime(PublicIp.Lifetime.Reserved)
                .build();
        when(vcnClient.createPublicIp(any(CreatePublicIpRequest.class)))
                .thenReturn(CreatePublicIpResponse.builder().publicIp(createdIp).build());
        when(vcnClient.updatePublicIp(any(UpdatePublicIpRequest.class)))
                .thenReturn(UpdatePublicIpResponse.builder().publicIp(createdIp).build());

        Map<String, Object> ipResp = service.createReservedPublicIp(9L, null, "web-eip", null);
        assertEquals("150.136.1.2", ipResp.get("ipAddress"));
        service.updateReservedPublicIp(9L, "ocid1.publicip.oc1..r1", "web-eip-2", null, true);
        service.deleteReservedPublicIp(9L, "ocid1.publicip.oc1..r1");
        verify(vcnClient).deletePublicIp(any(DeletePublicIpRequest.class));

        // Managed tenant without NETWORK_MANAGE must be rejected
        tenant.setPermissionMode(OciPermissions.MODE);
        tenant.setPermissionsJson("[\"BASIC_READ\"]");
        assertThrows(OciPermissionDeniedException.class, () ->
                service.createVcn(9L, "denied", "10.0.0.0/16", null, false, false));
        assertThrows(OciPermissionDeniedException.class, () ->
                service.deleteReservedPublicIp(9L, "ocid1.publicip.oc1..r1"));
    }
}
