// Object storage request constructors (buckets, objects, bucket details/update, and PAR lifecycle).
(function installOciStorageServices(global) {
  'use strict';
  const api = global.ociApi;
  const S = {};
  function mark(fn, method, path, encoding) { fn.endpoint = { method, path, encoding }; return fn; }
  function json(input, keys) { const o = input || {}, out = {}; (keys || Object.keys(o)).forEach(k => { if (o[k] !== undefined) out[k] = o[k]; }); return { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(out) }; }
  function queryString(input) { const q = new URLSearchParams(); Object.entries(input || {}).forEach(([k,v]) => { if (v !== undefined && v !== null && v !== '') q.set(k, String(v)); }); return q.toString(); }
  S.buckets = mark(i => api.request('/oci/storage/buckets?' + queryString(i)), 'GET', '/oci/storage/buckets', 'query-string');
  S.objects = mark(i => api.request('/oci/storage/objects?' + queryString(i)), 'GET', '/oci/storage/objects', 'query-string');
  S.createBucket = mark(i => api.request('/oci/storage/bucket/create', json(i, ['tenantId','bucketName','publicAccessType'])), 'POST', '/oci/storage/bucket/create', 'application/json');
  S.bucketDetails = mark(i => api.request('/oci/storage/bucket/details?' + queryString(i)), 'GET', '/oci/storage/bucket/details', 'query-string');
  S.updateBucket = mark(i => api.request('/oci/storage/bucket/update', json(i, ['tenantId','namespace','bucketName','publicAccessType','versioning','autoTiering'])), 'POST', '/oci/storage/bucket/update', 'application/json');
  S.parList = mark(i => api.request('/oci/storage/par/list?' + queryString(i)), 'GET', '/oci/storage/par/list', 'query-string');
  S.parCreate = mark(i => api.request('/oci/storage/par/create', json(i, ['tenantId','namespace','bucketName','name','accessType','objectName','bucketListingAction','validitySeconds','timeExpires'])), 'POST', '/oci/storage/par/create', 'application/json');
  S.parDelete = mark(i => api.request('/oci/storage/par/delete', json(i, ['tenantId','namespace','bucketName','parId'])), 'POST', '/oci/storage/par/delete', 'application/json');
  S.presigned = mark(i => api.request('/oci/storage/object/presigned', json(i, ['tenantId','namespace','bucketName','objectName','validitySeconds'])), 'POST', '/oci/storage/object/presigned', 'application/json');
  S.deleteBucket = mark(i => api.request('/oci/storage/bucket/delete', json(i, ['tenantId','namespace','bucketName'])), 'POST', '/oci/storage/bucket/delete', 'application/json');
  const MULTIPART_THRESHOLD = 50 * 1024 * 1024; // 50MB，与 Mac 端 StorageService 对齐
  const MULTIPART_CHUNK_SIZE = 10 * 1024 * 1024; // 10MB 分片

  S.multipartInitiate = mark(i => api.request('/oci/storage/object/multipart/initiate', json(i, ['tenantId','namespace','bucketName','objectName','contentType','totalSize','chunkSize'])), 'POST', '/oci/storage/object/multipart/initiate', 'application/json');
  S.multipartCommit = mark(i => api.request('/oci/storage/object/multipart/commit', json(i, ['tenantId','namespace','bucketName','objectName','uploadId','parts'])), 'POST', '/oci/storage/object/multipart/commit', 'application/json');
  S.multipartAbort = mark(i => api.request('/oci/storage/object/multipart/abort', json(i, ['tenantId','namespace','bucketName','objectName','uploadId'])), 'POST', '/oci/storage/object/multipart/abort', 'application/json');

  S.upload = mark(async function uploadObjectSmart(i) {
    const file = i?.file;
    if (file && typeof file.size === 'number' && file.size >= MULTIPART_THRESHOLD) {
      const tenantId = Number(i.tenantId);
      const namespace = i.namespace;
      const bucketName = i.bucketName;
      const objectName = i.objectName || file.name;
      const totalSize = file.size;
      const chunkSize = MULTIPART_CHUNK_SIZE;
      const initRes = await S.multipartInitiate({
        tenantId,
        namespace,
        bucketName,
        objectName,
        contentType: file.type || 'application/octet-stream',
        totalSize,
        chunkSize,
      });
      if (!initRes?.success || !initRes?.data?.uploadId) {
        throw new Error(initRes?.message || '初始化分片上传失败');
      }
      const uploadId = initRes.data.uploadId;
      const totalParts = Math.ceil(totalSize / chunkSize);
      const parts = [];
      try {
        for (let partNumber = 1; partNumber <= totalParts; partNumber++) {
          const start = (partNumber - 1) * chunkSize;
          const end = Math.min(totalSize, start + chunkSize);
          const chunk = file.slice(start, end);
          const fd = new FormData();
          fd.append('tenantId', String(tenantId));
          fd.append('namespace', namespace);
          fd.append('bucketName', bucketName);
          fd.append('objectName', objectName);
          fd.append('uploadId', uploadId);
          fd.append('partNumber', String(partNumber));
          fd.append('chunk', chunk, `${objectName}.part${partNumber}`);
          const partRes = await api.request('/oci/storage/object/multipart/part', { method: 'POST', body: fd });
          if (!partRes?.success || !partRes?.data?.etag) {
            throw new Error(partRes?.message || `分片 ${partNumber}/${totalParts} 上传失败`);
          }
          parts.push({ partNum: partNumber, etag: partRes.data.etag });
          if (typeof i?.onProgress === 'function') {
            i.onProgress(Math.round((partNumber / totalParts) * 100), partNumber, totalParts);
          }
        }
        const result = await S.multipartCommit({ tenantId, namespace, bucketName, objectName, uploadId, parts });
        if (!result?.success) throw new Error(result?.message || '提交分片上传失败');
        return result;
      } catch (err) {
        try { await S.multipartAbort({ tenantId, namespace, bucketName, objectName, uploadId }); } catch {}
        throw err;
      }
    }
    const fd = new FormData();
    ['tenantId','namespace','bucketName','objectName','file'].forEach(k => { if (i?.[k] !== undefined) fd.append(k, i[k]); });
    return api.request('/oci/storage/object/upload', { method: 'POST', body: fd });
  }, 'POST', '/oci/storage/object/upload', 'multipart/form-data');
  S.download = mark(i => api.request('/oci/storage/object/download?' + queryString(i)), 'GET', '/oci/storage/object/download', 'query-string');
  S.preview = mark(i => api.request('/oci/storage/object/preview?' + queryString(i)), 'GET', '/oci/storage/object/preview', 'query-string');
  S.deleteObject = mark(i => api.request('/oci/storage/object/delete', json(i, ['tenantId','namespace','bucketName','objectName'])), 'POST', '/oci/storage/object/delete', 'application/json');
  global.ociServices = global.ociServices || {};
  global.ociServices.storage = Object.freeze(S);
})(typeof window !== 'undefined' ? window : globalThis);
