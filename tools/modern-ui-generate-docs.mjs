import { writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { buildPageParity } from './modern-ui-page-parity.mjs';
import { countPageBaselineRequests } from './modern-ui-parity.mjs';

const isMain = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;

if (isMain) {
  const projectRoot = resolve(fileURLToPath(new URL('../', import.meta.url)));
  const parity = await buildPageParity(projectRoot);

  const statusSummary = {};
  for (const c of parity.contracts) statusSummary[c.status] = (statusSummary[c.status] || 0) + 1;
  const manifest = {
    generatedAt: new Date().toISOString(),
    endpointCount: parity.endpointCount,
    // Preserve the generated page-entry baseline while retaining all shared
    // action/service contracts in the manifest for coverage tests.
    modernRequestCount: countPageBaselineRequests(parity.contracts),
    modernRequestCountAll: parity.contracts.length,
    statusSummary,
    contracts: parity.contracts,
  };
  await writeFile(
    resolve(projectRoot, 'docs/modern-ui-contract-manifest.json'),
    `${JSON.stringify(manifest, null, 2)}\n`,
  );
  process.stdout.write(`wrote docs/modern-ui-contract-manifest.json (${parity.contracts.length} contracts)\n`);
}
