import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = path => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
const web = 'oci-server/src/main/resources/static/modern-ui';
const mac = 'oci-pool-mac/OciPool/Features/Instances/InstanceConsoleView.swift';

test('proxy forwards VNC to the fixed application endpoint and keeps tickets out of access logs', () => {
  for (const path of ['deploy/nginx.conf', 'deploy/nginx.dev.conf']) {
    const nginx = read(path);
    assert.doesNotMatch(nginx, /proxy_pass\s+http:\/\/app:\$/);
    const vncRoute = nginx.match(/location = \/ws\/vnc\s*\{([^}]*)\}/s)?.[1] ?? '';
    assert.match(vncRoute, /proxy_pass http:\/\/app:9856;/);
    assert.match(vncRoute, /access_log\s+\S+\s+ocip_vnc;/);
    const vncLog = nginx.match(/log_format ocip_vnc\s+([^;]+);/)?.[1] ?? '';
    assert.match(vncLog, /\$uri/);
    assert.doesNotMatch(vncLog, /\$(request(?:_uri)?\b|args|http_referer)/);
  }
});

test('Web and Mac use the server VNC URL and ask the control socket for a new ticket', () => {
  for (const path of [`${web}/src/instance-actions.jsx`, mac]) {
    const source = read(path);
    assert.match(source, /vncUrl/);
    assert.match(source, /refresh_vnc/);
    assert.doesNotMatch(source, /websockifyPort|\/websockify\/\{|vncToken/);
  }
  assert.doesNotMatch(read(`${web}/vendor/novnc/entry.mjs`), /buildVncUrl/);
  assert.doesNotMatch(read(mac), /cdn\.jsdelivr\.net/);
});

test('websockify exposes neither static files nor public network listeners', () => {
  const source = read('oci-server/src/main/java/com/nodewebzsz/ociserver/config/socket/WebsockifyConfig.java');
  assert.ok(!source.includes('--web='), 'websockify must not serve static files');
  assert.ok(!source.includes('0.0.0.0'), 'websockify must bind the loopback interface');
});
