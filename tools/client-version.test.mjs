import assert from 'node:assert/strict';
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { spawnSync } from 'node:child_process';
import test from 'node:test';

test('Mac version and update status belong to the installed client, independent of server currentVersion', () => {
  const models = readFileSync(new URL('../oci-pool-mac/OciPool/Features/Header/HeaderModels.swift', import.meta.url), 'utf8');
  assert.ok(models.includes('releaseVersion: String'), 'missing client-specific version policy');
  const directory = mkdtempSync(join(tmpdir(), 'oci-client-version-'));
  try {
    const struct = models.slice(models.indexOf('struct VersionCheckInfo'), models.indexOf('/// Mac client upgrade UI'));
    const script = join(directory, 'main.swift');
    writeFileSync(script, `import Foundation\n${struct}
let asset = "https://github.com/Nodewebzsz/oci-pool/releases/download/v1.1.68/OciPool-1.1.68.dmg"
let upToDate = VersionCheckInfo.clientCheck(appVersion: "1.1.68", serverVersion: "1.1.20", releaseVersion: "v1.1.68", dmgURL: asset)
precondition(upToDate.currentDisplay == "1.1.68" && !upToDate.needUpdate)
precondition(upToDate.serverVersion == "1.1.20")
let outdated = VersionCheckInfo.clientCheck(appVersion: "1.1.20", serverVersion: "1.1.68", releaseVersion: "1.1.68", dmgURL: asset)
precondition(outdated.currentDisplay == "1.1.20" && outdated.needUpdate)
precondition(outdated.dmgURL == asset && outdated.dmgFileName == "OciPool-1.1.68.dmg")
let numeric = VersionCheckInfo.clientCheck(appVersion: "1.1.9", releaseVersion: "1.1.10", dmgURL: asset)
precondition(numeric.needUpdate)
let unavailable = VersionCheckInfo.clientCheck(appVersion: "1.1.68", serverVersion: "1.1.99")
precondition(unavailable.currentDisplay == "1.1.68" && !unavailable.needUpdate && unavailable.latestDisplay == "—")
let page = VersionCheckInfo.clientCheck(appVersion: "1.1.20", releaseVersion: "1.1.68", dmgURL: "https://github.com/Nodewebzsz/oci-pool/releases")
precondition(!page.needUpdate && page.latestVersion.isEmpty && page.dmgURL.isEmpty)
print("client version policy passed")`);
    const result = spawnSync('swift', ['-module-cache-path', join(directory, 'cache'), script], { encoding:'utf8', timeout:120000 });
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stdout, /client version policy passed/);
  } finally { rmSync(directory, { recursive:true, force:true }); }
});
