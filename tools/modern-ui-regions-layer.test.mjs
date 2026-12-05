import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import vm from 'node:vm';
import test from 'node:test';

const root = new URL('../', import.meta.url);

test('API import pickers cover the OCI catalog on Web, Mac and iOS', async (t) => {
  const [server, web, mac, ios] = await Promise.all([
    'oci-common/src/main/java/com/nodewebzsz/ocicommon/enums/RegionEnum.java',
    'oci-server/src/main/resources/static/modern-ui/src/data.jsx',
    'oci-pool-mac/OciPool/Features/Tenants/TenantsModels.swift',
    'oci-pool-ios/OciPoolIOS/Features/Tenants/TenantApiImportSheet.swift',
  ].map(path => readFile(new URL(path, root), 'utf8')));
  const codes = (source) => [...source.matchAll(/['"]([a-z]{2}-[a-z0-9]+-\d+)['"]/g)]
    .map(([, code]) => code).sort();
  const expected = codes(server);
  assert.ok(expected.includes('me-riyadh-1'));

  const catalogs = {
    Web: web.match(/const REGIONS = \[([\s\S]*?)\];/)?.[1],
    Mac: mac.match(/enum TenantKnownRegions \{\s*static let oci: \[SelectOption\] = \[([\s\S]*?)\]\.map/)?.[1],
    iOS: ios.match(/static let (?:commonRegions|regions): [^\n]+ = \[([\s\S]*?)\n    \]/)?.[1],
  };
  await Promise.all(Object.entries(catalogs).map(([platform, catalog]) => t.test(platform, () => {
    assert.ok(catalog, `${platform} import catalog exists`);
    assert.deepEqual(codes(catalog), expected);
  })));
});

test('world map classifies 4 region coverage states while preserving vector projection in Web and Mac', async () => {
  const src = await readFile(new URL('oci-server/src/main/resources/static/modern-ui/src/page-regions.jsx', root), 'utf8');
  const macMap = await readFile(new URL('oci-pool-mac/OciPool/Features/Regions/RegionWorldMapView.swift', root), 'utf8');

  assert.match(src, /function\s+classifyRegionCoverage\b/);
  assert.doesNotMatch(src, /landMask/);
  assert.match(macMap, /unlinkedReleased|uncoveredReleased/);

  const start = src.indexOf('function classifyRegionCoverage');
  const end = src.indexOf('// --- END REGION COVERAGE HELPERS ---');
  assert.ok(start >= 0 && end > start);
  const ctx = { Boolean };
  vm.createContext(ctx);
  vm.runInContext(src.slice(start, end), ctx);

  assert.equal(ctx.classifyRegionCoverage({ mine: true, released: true }), 'linked_active');
  assert.equal(ctx.classifyRegionCoverage({ mine: true, released: false }), 'linked_idle');
  assert.equal(ctx.classifyRegionCoverage({ mine: false, released: true }), 'unlinked_released');
  assert.equal(ctx.classifyRegionCoverage({ mine: false, released: false }), 'unlinked_unreleased');
});
