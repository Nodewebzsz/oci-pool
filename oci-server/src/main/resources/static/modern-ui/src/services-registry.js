// OCI 容器镜像仓库 (OCIR) 前端请求封装
(function installOciRegistryServices(global) {
  'use strict';
  const api = global.ociApi;
  const S = {};

  function mark(fn, method, path, encoding) {
    fn.endpoint = { method, path, encoding };
    return fn;
  }

  function json(input, keys) {
    const o = input || {};
    const out = {};
    (keys || Object.keys(o)).forEach(k => {
      if (o[k] !== undefined) out[k] = o[k];
    });
    return {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(out),
    };
  }

  function queryString(input) {
    const q = new URLSearchParams();
    Object.entries(input || {}).forEach(([k, v]) => {
      if (v !== undefined && v !== null && v !== '') q.set(k, String(v));
    });
    return q.toString();
  }

  S.overview = mark(
    i => api.request('/api/oci/container-registry/overview?' + queryString(i)),
    'GET', '/api/oci/container-registry/overview', 'query-string'
  );
  S.images = mark(
    i => api.request('/api/oci/container-registry/images?' + queryString(i)),
    'GET', '/api/oci/container-registry/images', 'query-string'
  );
  S.imageDetail = mark(
    i => api.request('/api/oci/container-registry/image/detail?' + queryString(i)),
    'GET', '/api/oci/container-registry/image/detail', 'query-string'
  );
  S.createRepo = mark(
    i => api.request('/api/oci/container-registry/repository/create', json(i, ['tenantId', 'displayName', 'isPublic', 'isImmutable', 'readmeContent'])),
    'POST', '/api/oci/container-registry/repository/create', 'application/json'
  );
  S.updateRepo = mark(
    i => api.request('/api/oci/container-registry/repository/update', json(i, ['tenantId', 'repositoryId', 'isPublic', 'isImmutable', 'readmeContent'])),
    'POST', '/api/oci/container-registry/repository/update', 'application/json'
  );
  S.deleteRepo = mark(
    i => api.request('/api/oci/container-registry/repository/delete', json(i, ['tenantId', 'repositoryId'])),
    'POST', '/api/oci/container-registry/repository/delete', 'application/json'
  );
  S.deleteImage = mark(
    i => api.request('/api/oci/container-registry/image/delete', json(i, ['tenantId', 'imageId'])),
    'POST', '/api/oci/container-registry/image/delete', 'application/json'
  );
  S.updateConfig = mark(
    i => api.request('/api/oci/container-registry/config/update', json(i, ['tenantId', 'isRepositoryCreatedOnFirstPush'])),
    'POST', '/api/oci/container-registry/config/update', 'application/json'
  );

  global.ociServices = global.ociServices || {};
  global.ociServices.registry = Object.freeze(S);
})(typeof window !== 'undefined' ? window : globalThis);
