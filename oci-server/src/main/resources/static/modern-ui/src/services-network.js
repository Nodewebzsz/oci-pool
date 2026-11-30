// OCI 租户级网络管理 (VCN / 子网 / 路由表 / 安全列表 / 网关 / 保留公网 IP) 前端服务封装
(function installOciNetworkServices(global) {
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
    i => api.request('/api/oci/network/overview?' + queryString(i)),
    'GET', '/api/oci/network/overview', 'query-string'
  );
  S.vcnDetail = mark(
    i => api.request('/api/oci/network/vcn-detail?' + queryString(i)),
    'GET', '/api/oci/network/vcn-detail', 'query-string'
  );
  S.createVcn = mark(
    i => api.request('/api/oci/network/vcn/create', json(i, ['tenantId', 'displayName', 'cidrBlock', 'dnsLabel', 'isIpv6Enabled', 'quickSetup'])),
    'POST', '/api/oci/network/vcn/create', 'application/json'
  );
  S.deleteVcn = mark(
    i => api.request('/api/oci/network/vcn/delete', json(i, ['tenantId', 'vcnId'])),
    'POST', '/api/oci/network/vcn/delete', 'application/json'
  );
  S.createSubnet = mark(
    i => api.request('/api/oci/network/subnet/create', json(i, ['tenantId', 'vcnId', 'compartmentId', 'displayName', 'cidrBlock', 'prohibitPublicIpOnVnic', 'routeTableId', 'securityListId', 'dnsLabel'])),
    'POST', '/api/oci/network/subnet/create', 'application/json'
  );
  S.deleteSubnet = mark(
    i => api.request('/api/oci/network/subnet/delete', json(i, ['tenantId', 'subnetId'])),
    'POST', '/api/oci/network/subnet/delete', 'application/json'
  );
  S.mutateRouteRule = mark(
    i => api.request('/api/oci/network/route-table/rules', json(i, ['tenantId', 'routeTableId', 'action', 'destination', 'destinationType', 'networkEntityId', 'description', 'ruleIndex'])),
    'POST', '/api/oci/network/route-table/rules', 'application/json'
  );
  S.mutateSecurityListRule = mark(
    i => api.request('/api/oci/network/security-list/rules', json(i, ['tenantId', 'securityListId', 'direction', 'action', 'cidr', 'protocol', 'portMin', 'portMax', 'isStateless', 'description', 'ruleIndex'])),
    'POST', '/api/oci/network/security-list/rules', 'application/json'
  );
  S.mutateInternetGateway = mark(
    i => api.request('/api/oci/network/internet-gateway/action', json(i, ['tenantId', 'vcnId', 'compartmentId', 'gatewayId', 'action', 'displayName', 'isEnabled'])),
    'POST', '/api/oci/network/internet-gateway/action', 'application/json'
  );
  S.mutateNatGateway = mark(
    i => api.request('/api/oci/network/nat-gateway/action', json(i, ['tenantId', 'vcnId', 'compartmentId', 'gatewayId', 'action', 'displayName'])),
    'POST', '/api/oci/network/nat-gateway/action', 'application/json'
  );
  S.createPublicIp = mark(
    i => api.request('/api/oci/network/public-ip/create', json(i, ['tenantId', 'compartmentId', 'displayName', 'privateIpId'])),
    'POST', '/api/oci/network/public-ip/create', 'application/json'
  );
  S.updatePublicIp = mark(
    i => api.request('/api/oci/network/public-ip/update', json(i, ['tenantId', 'publicIpId', 'displayName', 'privateIpId', 'unassign'])),
    'POST', '/api/oci/network/public-ip/update', 'application/json'
  );
  S.deletePublicIp = mark(
    i => api.request('/api/oci/network/public-ip/delete', json(i, ['tenantId', 'publicIpId'])),
    'POST', '/api/oci/network/public-ip/delete', 'application/json'
  );

  global.ociServices = global.ociServices || {};
  global.ociServices.network = Object.freeze(S);
})(typeof window !== 'undefined' ? window : globalThis);
