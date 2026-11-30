// OCI Run Command 云端免 SSH 远程命令执行前端服务封装 (/api/oci/run-command/*)
(function installOciRunCommandServices(global) {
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

  S.executions = mark(
    i => api.request('/api/oci/run-command/executions?' + queryString(i)),
    'GET', '/api/oci/run-command/executions', 'query-string'
  );
  S.execution = mark(
    i => api.request('/api/oci/run-command/execution?' + queryString(i)),
    'GET', '/api/oci/run-command/execution', 'query-string'
  );
  S.execute = mark(
    i => api.request('/api/oci/run-command/execute', json(i, ['instanceId', 'displayName', 'scriptText', 'timeoutSeconds'])),
    'POST', '/api/oci/run-command/execute', 'application/json'
  );
  S.cancel = mark(
    i => api.request('/api/oci/run-command/cancel', json(i, ['instanceId', 'commandId'])),
    'POST', '/api/oci/run-command/cancel', 'application/json'
  );

  global.ociServices = global.ociServices || {};
  global.ociServices.runCommand = Object.freeze(S);
})(typeof window !== 'undefined' ? window : globalThis);
