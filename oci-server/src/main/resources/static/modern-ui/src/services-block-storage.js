// OCI 块存储与快照管理前端服务封装 (/api/oci/block-storage/*)
(function installOciBlockStorageServices(global) {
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
    i => api.request('/api/oci/block-storage/overview?' + queryString(i)),
    'GET', '/api/oci/block-storage/overview', 'query-string'
  );
  S.createVolume = mark(
    i => api.request('/api/oci/block-storage/volume/create', json(i, ['tenantId', 'compartmentId', 'availabilityDomain', 'displayName', 'sizeInGBs', 'vpusPerGB', 'volumeBackupId'])),
    'POST', '/api/oci/block-storage/volume/create', 'application/json'
  );
  S.updateVolume = mark(
    i => api.request('/api/oci/block-storage/volume/update', json(i, ['tenantId', 'volumeId', 'displayName', 'sizeInGBs', 'vpusPerGB'])),
    'POST', '/api/oci/block-storage/volume/update', 'application/json'
  );
  S.deleteVolume = mark(
    i => api.request('/api/oci/block-storage/volume/delete', json(i, ['tenantId', 'volumeId'])),
    'POST', '/api/oci/block-storage/volume/delete', 'application/json'
  );
  S.attachVolume = mark(
    i => api.request('/api/oci/block-storage/volume/attach', json(i, ['tenantId', 'volumeId', 'instanceId', 'displayName', 'isReadOnly', 'isShareable'])),
    'POST', '/api/oci/block-storage/volume/attach', 'application/json'
  );
  S.detachVolume = mark(
    i => api.request('/api/oci/block-storage/volume/detach', json(i, ['tenantId', 'attachmentId'])),
    'POST', '/api/oci/block-storage/volume/detach', 'application/json'
  );
  S.createVolumeBackup = mark(
    i => api.request('/api/oci/block-storage/volume-backup/create', json(i, ['tenantId', 'volumeId', 'displayName', 'type'])),
    'POST', '/api/oci/block-storage/volume-backup/create', 'application/json'
  );
  S.deleteVolumeBackup = mark(
    i => api.request('/api/oci/block-storage/volume-backup/delete', json(i, ['tenantId', 'backupId'])),
    'POST', '/api/oci/block-storage/volume-backup/delete', 'application/json'
  );
  S.copyVolumeBackup = mark(
    i => api.request('/api/oci/block-storage/volume-backup/copy', json(i, ['tenantId', 'backupId', 'destinationRegion', 'displayName'])),
    'POST', '/api/oci/block-storage/volume-backup/copy', 'application/json'
  );
  S.updateBootVolume = mark(
    i => api.request('/api/oci/block-storage/boot-volume/update', json(i, ['tenantId', 'bootVolumeId', 'displayName', 'sizeInGBs', 'vpusPerGB'])),
    'POST', '/api/oci/block-storage/boot-volume/update', 'application/json'
  );
  S.deleteBootVolume = mark(
    i => api.request('/api/oci/block-storage/boot-volume/delete', json(i, ['tenantId', 'bootVolumeId'])),
    'POST', '/api/oci/block-storage/boot-volume/delete', 'application/json'
  );
  S.createBootBackup = mark(
    i => api.request('/api/oci/block-storage/boot-backup/create', json(i, ['tenantId', 'bootVolumeId', 'displayName', 'type'])),
    'POST', '/api/oci/block-storage/boot-backup/create', 'application/json'
  );
  S.deleteBootBackup = mark(
    i => api.request('/api/oci/block-storage/boot-backup/delete', json(i, ['tenantId', 'backupId'])),
    'POST', '/api/oci/block-storage/boot-backup/delete', 'application/json'
  );
  S.copyBootBackup = mark(
    i => api.request('/api/oci/block-storage/boot-backup/copy', json(i, ['tenantId', 'backupId', 'destinationRegion', 'displayName'])),
    'POST', '/api/oci/block-storage/boot-backup/copy', 'application/json'
  );

  global.ociServices = global.ociServices || {};
  global.ociServices.blockStorage = Object.freeze(S);
})(typeof window !== 'undefined' ? window : globalThis);
