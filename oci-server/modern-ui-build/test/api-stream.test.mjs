import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL('../../src/main/resources/static/modern-ui/src/api.jsx', import.meta.url), 'utf8');
function client(fetch) {
  const window = { fetch };
  runInNewContext(source, { window, TextDecoder });
  return window.ociApi;
}

test('POST SSE keeps credentials in the body and decodes fragmented UTF-8/CRLF frames', async () => {
  const encoded = new TextEncoder().encode('event: log\r\ndata: 准备\r\ndata: 第二行\r\n\r\nevent: complete\ndata: 完成\n\n');
  let calls = 0;
  const api = client(async (path, options) => {
    calls++;
    assert.equal(path, '/oci/instance/quickDD');
    assert.equal(options.method, 'POST');
    assert.equal(options.credentials, 'include');
    assert.equal(options.headers.Accept, 'text/event-stream');
    assert.equal(JSON.parse(options.body).ddPassword, 'test+secret&=');
    return new Response(new ReadableStream({ start(controller) {
      for (let i = 0; i < encoded.length; i += 2) controller.enqueue(encoded.slice(i, i + 2));
      controller.close();
    } }), { headers: { 'content-type': 'text/event-stream;charset=UTF-8' } });
  });
  const events = [];
  await api.stream('/oci/instance/quickDD', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ddPassword: 'test+secret&=' }),
  }, (event, data) => events.push([event, data]));
  assert.deepEqual(events, [['log', '准备\n第二行'], ['complete', '完成']]);
  assert.equal(calls, 1, 'destructive operations must never automatically reconnect');
});

test('SSE rejects a redirected HTML login response', async () => {
  const api = client(async () => new Response('<html>login</html>', { headers: { 'content-type': 'text/html' } }));
  await assert.rejects(api.stream('/oci/instance/quickDD', { method: 'POST' }, () => {}), /SSE/);
});
