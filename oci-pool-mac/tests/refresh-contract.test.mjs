import assert from 'node:assert/strict';
import { execFile as execFileCallback } from 'node:child_process';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

const execFile = promisify(execFileCallback);
const tenant = { tenantId: '7' };

// Run after the AGENTS.md Debug build. Link the compiled app services, including their real HTTP client.
const products = fileURLToPath(new URL('../.build/ui-dev/Build/Products/Debug/', import.meta.url));
const macOS = fileURLToPath(new URL('../.build/ui-preview/OciPool.app/Contents/MacOS/', import.meta.url));

function read(path, call, query = tenant) {
  return {
    call,
    normal: { method: 'GET', path, query },
    refreshed: { method: 'GET', path, query: { ...query, refresh: 'true' } },
  };
}

function postRead(path, call, body) {
  return {
    call,
    normal: { method: 'POST', path, query: {}, body },
    refreshed: { method: 'POST', path, query: {}, body: { ...body, refresh: true } },
  };
}

const reads = [
  read('/system/ai/modelsByTenant', 'ai.listModels(tenantId: "7")'),
  read('/ai/models', 'chat.models(tenantId: 7)'),
  read('/tenants/region-summary', 'tenants.regionSummary(tenantId: 7)'),
  read('/tenants/subscribed-regions-data', 'tenants.subscribedRegions(tenantId: 7)'),
  read('/tenants/unsubscribed-regions', 'tenants.unsubscribedRegions(tenantId: 7)'),
  read('/tenants/quota/always-free-summary', 'tenants.alwaysFreeQuotaSummary(tenantId: 7)'),
  read('/tenants/quota', 'tenants.quota(tenantId: 7, service: "compute", page: 2, pageSize: 20)',
    { ...tenant, serviceName: 'compute', page: '2', pageSize: '20' }),
  read('/api/oci/network/overview', 'network.getOverview(tenantId: 7)'),
  read('/api/oci/network/vcn-detail', 'network.getVcnDetail(tenantId: 7, vcnId: "vcn", compartmentId: "comp")',
    { ...tenant, vcnId: 'vcn', compartmentId: 'comp' }),
  read('/api/oci/block-storage/overview', 'block.getOverview(tenantId: 7)'),
  read('/oci/storage/buckets', 'storage.listBuckets(tenantId: 7, limit: 20, pageToken: nil)',
    { ...tenant, limit: '20' }),
  read('/api/oci/container-registry/overview', 'registry.getOverview(tenantId: 7)'),
  read('/api/oci/container-registry/images',
    'registry.listImages(tenantId: 7, repositoryId: "repo", repositoryName: "test", namespace: "ns")',
    { ...tenant, repositoryId: 'repo', repositoryName: 'test', namespace: 'ns' }),
  read('/tenants/security-rules', 'tenants.securityRules(tenantId: 7, type: "ingress")',
    { ...tenant, type: 'ingress' }),
  read('/tenants/security-rules', 'tenants.securityRules(tenantId: 7, type: "egress")',
    { ...tenant, type: 'egress' }),
  read('/tenants/oracle-users', 'tenants.listUsers(tenantId: 7)'),
  read('/tenants/oracle-users/api-keys', 'tenants.listUserApiKeys(tenantId: 7, userId: "user")',
    { ...tenant, userId: 'user' }),
  read('/tenants/oracle-users/credentials', 'tenants.getUserCredentials(tenantId: 7, userId: "user")',
    { ...tenant, userId: 'user' }),
  read('/tenants/oracle-policies', 'tenants.listPoliciesAudit(tenantId: 7)'),
  read('/tenants/mfa/status', 'tenants.mfaStatus(tenantId: 7)'),
  postRead('/tenants/oracle-users/getPasspolicy', 'tenants.getPasswordPolicy(tenantId: 7)', { tenantId: 7 }),
  postRead('/cost/query', 'tenants.queryCost(tenantId: 7, start: "2026-12-01", end: "2026-12-03")',
    { ...tenant, startDate: '2026-12-01', endDate: '2026-12-03' }),
  postRead('/tenants/querySystemImages', 'tenants.querySystemImages(tenantId: 7, shapeType: "ARM")',
    { ...tenant, shapeType: 'ARM' }),
];

test('Mac preserves refresh contracts and automatically queries the first quota page', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'oci-mac-refresh-'));
  const requests = [];
  let buckets = [{ name: 'original', namespace: 'ns' }];
  let vnics = [{ vnicId: 'primary' }, { vnicId: 'secondary' }];
  const server = createServer(async (request, response) => {
    const chunks = [];
    for await (const chunk of request) chunks.push(chunk);
    const body = chunks.length ? JSON.parse(Buffer.concat(chunks)) : undefined;
    const url = new URL(request.url, 'http://localhost');
    requests.push({
      method: request.method,
      path: url.pathname,
      query: Object.fromEntries(url.searchParams),
      ...(body === undefined ? {} : { body }),
    });

    let result = { success: true, data: {} };
    if (url.pathname === '/tenants/listRegions') {
      result = url.searchParams.get('parentId') === '7' ? [{ id: '71', region: 'us-ashburn-1' }] : [];
    } else if (url.pathname === '/oci/storage/bucket/create') {
      buckets = [...buckets, { name: body.bucketName, namespace: 'ns' }];
    } else if (url.pathname === '/oci/storage/buckets') {
      result.data = { items: buckets, nextPage: 'next' };
    } else if (url.pathname === '/oci/vnic/delete') {
      vnics = vnics.filter(vnic => vnic.vnicId !== body.vnicId);
    } else if (url.pathname.startsWith('/oci/vnic/')) {
      result.data = { vnicList: vnics };
    } else if (url.pathname === '/tenants/oracle-users/getPasspolicy' || url.pathname === '/cost/query') {
      result.data = [];
    }

    response.writeHead(200, { 'content-type': 'application/json' });
    response.end(JSON.stringify(result));
  });
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  try {
    const source = join(directory, 'Contract.swift');
    const runner = join(directory, 'refresh-contract');
    const swiftReads = reads.flatMap(({ call }) => [
      `_ = try await ${call}`,
      `_ = try await ${call.slice(0, -1)}, refresh: true)`,
    ]).join('\n        ');
    await writeFile(source, `
import Foundation
@testable import OciPool

@main
struct RefreshContract {
    @MainActor
    static func main() async throws {
        let baseURL = CommandLine.arguments[1]
        let ai = AiModelsService(baseURL: baseURL)
        let chat = AiChatService(baseURL: baseURL)
        let tenants = TenantsService(baseURL: baseURL)
        let network = NetworkService(baseURL: baseURL)
        let block = BlockStorageService(baseURL: baseURL)
        let storage = StorageService(baseURL: baseURL)
        let registry = RegistryService(baseURL: baseURL)
        let vnic = InstanceVnicService(baseURL: baseURL)
        ${swiftReads}

        _ = try await storage.listBuckets(tenantId: 7, limit: 20, pageToken: "next")
        try await storage.createBucket(tenantId: 7, name: "created", access: "NoPublicAccess")
        let updated = try await storage.listBuckets(tenantId: 7, limit: 20, pageToken: nil)
        precondition(updated.items.map(\\.name) == ["original", "created"])

        let initial = try await vnic.loadData(ociInstanceId: "instance")
        let refreshed = try await vnic.refresh(ociInstanceId: "instance")
        precondition(initial.vnics.count == 2 && refreshed.vnics.count == 2)
        _ = try await vnic.deleteVnic(ociInstanceId: "instance", vnicId: "secondary")
        let remaining = try await vnic.loadData(ociInstanceId: "instance")
        precondition(remaining.vnics.map(\\.id) == ["primary"])

        let model = TenantsViewModel()
        precondition(model.quotaParent == nil && AppSession.shared.serverURL == baseURL)
        for id in [7, 8] {
            var parent = TenantItem()
            parent.id = Int64(id)
            model.openQuota(parent)
            for _ in 0..<80 {
                if model.quotaHasLoadedOnce && model.quotaSummaryTenantId == model.quotaTenantId { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            model.closeQuota()
        }
    }
}
`);
    await execFile('xcrun', ['swiftc', '-parse-as-library', '-I', products, source,
      join(macOS, 'OciPool.debug.dylib'), '-Xlinker', '-rpath', '-Xlinker', macOS, '-o', runner], { timeout: 60_000 });
    const baseURL = `http://127.0.0.1:${server.address().port}`;
    await execFile(runner, [baseURL, '-deploymentMode', 'remote', '-serverURL', baseURL, '-remoteServerURL', baseURL],
      { timeout: 30_000 });

    const serviceRequests = [
      ...reads.flatMap(({ normal, refreshed }) => [normal, refreshed]),
      { method: 'GET', path: '/oci/storage/buckets', query: { ...tenant, limit: '20', pageToken: 'next' } },
      { method: 'POST', path: '/oci/storage/bucket/create', query: {},
        body: { tenantId: 7, bucketName: 'created', publicAccessType: 'NoPublicAccess' } },
      { method: 'GET', path: '/oci/storage/buckets', query: { ...tenant, limit: '20' } },
      { method: 'GET', path: '/oci/vnic/loadData', query: { instanceId: 'instance' } },
      { method: 'GET', path: '/oci/vnic/refresh', query: { instanceId: 'instance' } },
      { method: 'POST', path: '/oci/vnic/delete', query: {}, body: { instanceId: 'instance', vnicId: 'secondary' } },
      { method: 'GET', path: '/oci/vnic/loadData', query: { instanceId: 'instance' } },
    ];
    assert.deepEqual(requests.slice(0, serviceRequests.length), serviceRequests);
    const initialQuotaRequests = requests.slice(serviceRequests.length);
    assert.deepEqual(initialQuotaRequests.filter(({ path }) => path === '/tenants/listRegions'), [
      { method: 'GET', path: '/tenants/listRegions', query: { parentId: '7' } },
      { method: 'GET', path: '/tenants/listRegions', query: { parentId: '8' } },
    ]);
    assert.deepEqual(initialQuotaRequests.filter(({ path }) => path === '/tenants/quota'), ['71', '8'].map(tenantId => ({
      method: 'GET',
      path: '/tenants/quota',
      query: { tenantId, serviceName: 'compute', page: '0', pageSize: '20' },
    })));
    assert.deepEqual(initialQuotaRequests.filter(({ path }) => path === '/tenants/quota/always-free-summary'),
      ['71', '8'].map(tenantId => ({ method: 'GET', path: '/tenants/quota/always-free-summary', query: { tenantId } })));
  } finally {
    await new Promise(resolve => server.close(resolve));
    await rm(directory, { recursive: true, force: true });
  }
});
