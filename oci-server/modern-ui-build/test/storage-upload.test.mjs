import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

test('failed multipart commit aborts uploaded parts without touching cloud services', async () => {
  const paths = [];
  const window = { ociApi: { request: async path => {
    paths.push(path);
    if (path.endsWith('/initiate')) return { success: true, data: { uploadId: 'test-upload' } };
    if (path.endsWith('/part')) return { success: true, data: { etag: 'test-etag' } };
    if (path.endsWith('/commit')) return { success: false, message: 'commit rejected' };
    return { success: true };
  } } };
  runInNewContext(readFileSync(new URL('../../src/main/resources/static/modern-ui/src/services-storage.js', import.meta.url), 'utf8'), { window, FormData });
  await assert.rejects(window.ociServices.storage.upload({ tenantId: 1, namespace: 'test', bucketName: 'test', file: {
    size: 50 * 1024 * 1024, name: 'test.bin', type: 'application/octet-stream', slice: () => new Blob(['test']),
  } }), /commit rejected/);
  assert.equal(paths.filter(p => p.endsWith('/part')).length, 5);
  assert.equal(paths.at(-1), '/oci/storage/object/multipart/abort');
});
