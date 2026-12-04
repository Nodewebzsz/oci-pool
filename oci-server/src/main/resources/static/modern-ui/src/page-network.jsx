// OCI 租户级网络管理页面（VCN 总览 + 保留公网 IP + VCN 全栈下钻管理）
// 严格使用语义化 CSS 变量，全面适配 Claude / 经典 × 深浅色四套主题，完整接入 i18n。

function NetworkPage() {
  const { t: tr } = useT();
  const shell = useShell();

  const [tenants, setTenants] = React.useState([]);
  const [tenantId, setTenantId] = React.useState(() => {
    try { return String(window.ociRouter?.read?.()?.query?.tenantId || ''); } catch (_) { return ''; }
  });

  const [loading, setLoading] = React.useState(false);
  const [errorMsg, setErrorMsg] = React.useState('');
  const [overview, setOverview] = React.useState(null);
  const [overviewTab, setOverviewTab] = React.useState('vcns'); // 'vcns' | 'publicIps'

  // VCN 下钻态
  const [activeVcn, setActiveVcn] = React.useState(null);
  const [detailLoading, setDetailLoading] = React.useState(false);
  const [vcnDetail, setVcnDetail] = React.useState(null);
  const [detailTab, setDetailTab] = React.useState('subnets'); // subnets | routeTables | securityLists | gateways | nsgDhcp

  const reqSeqRef = React.useRef(0);

  React.useEffect(() => {
    let alive = true;
    window.ociServices.tenant.listParentTenants()
      .then(rows => {
        if (!alive) return;
        const list = (Array.isArray(rows) ? rows : [])
          .filter(t => t.cloudType == null || Number(t.cloudType) === 1)
          .map(t => ({ ...t, id: String(t.id) }))
          .sort((a, b) => (a.tenancyName || a.name || '').localeCompare(b.tenancyName || b.name || '', undefined, { sensitivity: 'base' }));
        setTenants(list);
        setTenantId(prev => {
          if (prev && list.some(t => t.id === prev)) return prev;
          return prev || (list[0] ? list[0].id : '');
        });
      })
      .catch(() => { if (alive) setTenants([]); });
    return () => { alive = false; };
  }, []);

  const unwrap = (json, fallback) => {
    if (json && json.success === false) throw new Error(json.message || json.msg || fallback);
    return json && 'data' in json ? json.data : json;
  };

  const copyText = async (val, tip) => {
    if (!val) return;
    try {
      await navigator.clipboard.writeText(val);
      shell.showToast(tip || tr('net.copied'), { kind: 'success' });
    } catch (_) {}
  };

  const loadOverview = React.useCallback(async (refresh = false) => {
    if (!tenantId) {
      setOverview(null);
      setActiveVcn(null);
      setVcnDetail(null);
      return;
    }
    const seq = ++reqSeqRef.current;
    setLoading(true);
    setErrorMsg('');
    try {
      const json = await window.ociServices.network.overview({ tenantId, refresh: refresh ? true : undefined });
      if (seq !== reqSeqRef.current) return;
      setOverview(unwrap(json, tr('net.loadOverviewFail')));
    } catch (e) {
      if (seq !== reqSeqRef.current) return;
      setOverview(null);
      setErrorMsg(e.message || tr('net.loadOverviewFail'));
    } finally {
      if (seq === reqSeqRef.current) setLoading(false);
    }
  }, [tenantId, tr]);

  const loadVcnDetail = React.useCallback(async (vcn, refresh = false) => {
    if (!tenantId || !vcn) return;
    setDetailLoading(true);
    setErrorMsg('');
    try {
      const json = await window.ociServices.network.vcnDetail({
        tenantId,
        vcnId: vcn.id,
        compartmentId: vcn.compartmentId || undefined,
        refresh: refresh ? true : undefined,
      });
      setVcnDetail(unwrap(json, tr('net.loadDetailFail')));
    } catch (e) {
      setErrorMsg(e.message || tr('net.loadDetailFail'));
    } finally {
      setDetailLoading(false);
    }
  }, [tenantId, tr]);

  React.useEffect(() => {
    setActiveVcn(null);
    setVcnDetail(null);
    loadOverview();
  }, [tenantId]);

  const canManage = (vcnDetail?.canManage ?? overview?.canManage) !== false;
  const summary = overview?.summary || {
    vcnCount: 0, subnetCount: 0, routeTableCount: 0, securityListCount: 0,
    gatewayCount: 0, internetGatewayCount: 0, natGatewayCount: 0, serviceGatewayCount: 0,
    nsgCount: 0, publicIpCount: 0,
  };
  const vcns = overview?.vcns || [];
  const publicIps = overview?.publicIps || [];

  const confirmAndRun = async (title, message, action, okMsg, reloadDetail = false) => {
    const ok = await shell.confirm({ title, message, confirmLabel: tr('net.confirm'), danger: true });
    if (!ok) return;
    try {
      const json = await action();
      unwrap(json, tr('net.opFail'));
      shell.showToast(okMsg, { kind: 'success' });
      if (reloadDetail && activeVcn) {
        await loadVcnDetail(activeVcn);
      } else {
        await loadOverview();
      }
    } catch (e) {
      shell.showToast(e.message || tr('net.opFail'), { kind: 'error' });
    }
  };

  // ── 弹窗：创建 VCN ──
  const openCreateVcnModal = () => {
    const form = { displayName: '', cidrBlock: '10.0.0.0/16', dnsLabel: '', isIpv6Enabled: false, quickSetup: true, submitting: false };
    const render = () => shell.openModal({
      title: tr('net.createVcnTitle'),
      subtitle: tr('net.createVcnSub'),
      icon: 'network',
      iconColor: 'var(--accent)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
          <FormRow label={tr('net.vcnName')} required>
            <TextInput value={form.displayName} onChange={v => { form.displayName = v; render(); }} placeholder="prod-vcn" />
          </FormRow>
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
            <FormRow label={tr('net.ipv4Cidr')} required>
              <TextInput value={form.cidrBlock} onChange={v => { form.cidrBlock = v; render(); }} placeholder="10.0.0.0/16" mono />
            </FormRow>
            <FormRow label={tr('net.dnsLabelOpt')}>
              <TextInput value={form.dnsLabel} onChange={v => { form.dnsLabel = v; render(); }} placeholder="prodvcn" mono />
            </FormRow>
          </div>
          <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12, color: 'var(--fg-1)', cursor: 'pointer' }}>
            <input type="checkbox" checked={form.quickSetup} onChange={e => { form.quickSetup = e.target.checked; render(); }} />
            <span>{tr('net.quickSetup')}</span>
          </label>
          <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12, color: 'var(--fg-1)', cursor: 'pointer' }}>
            <input type="checkbox" checked={form.isIpv6Enabled} onChange={e => { form.isIpv6Enabled = e.target.checked; render(); }} />
            <span>{tr('net.enableIpv6')}</span>
          </label>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button variant="primary" loading={form.submitting} onClick={async () => {
            if (!form.displayName.trim()) { shell.showToast(tr('net.vcnNameWarn'), { kind: 'warning' }); return; }
            form.submitting = true; render();
            try {
              const json = await window.ociServices.network.createVcn({
                tenantId,
                displayName: form.displayName.trim(),
                cidrBlock: form.cidrBlock.trim() || '10.0.0.0/16',
                dnsLabel: form.dnsLabel.trim() || undefined,
                isIpv6Enabled: form.isIpv6Enabled,
                quickSetup: form.quickSetup,
              });
              unwrap(json, tr('net.createVcnFail'));
              shell.closeModal();
              shell.showToast(tr('net.createVcnOk'), { kind: 'success' });
              loadOverview();
            } catch (e) {
              form.submitting = false; render();
              shell.showToast(e.message || tr('net.createVcnFail'), { kind: 'error' });
            }
          }}>{tr('net.createVcnBtn')}</Button>
        </div>
      ),
    });
    render();
  };

  // ── 弹窗：申请保留公网 IP ──
  const openCreatePublicIpModal = () => {
    const form = { displayName: '', privateIpId: '', submitting: false };
    const render = () => shell.openModal({
      title: tr('net.createIpTitle'),
      subtitle: tr('net.createIpSub'),
      icon: 'globe',
      iconColor: 'var(--cyan)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
          <FormRow label={tr('net.displayName')}>
            <TextInput value={form.displayName} onChange={v => { form.displayName = v; render(); }} placeholder="edge-reserved-ip" />
          </FormRow>
          <FormRow label={tr('net.initPrivateIpLabel')} hint={tr('net.initPrivateIpHint')}>
            <TextInput value={form.privateIpId} onChange={v => { form.privateIpId = v; render(); }} placeholder="ocid1.privateip.oc1..." mono />
          </FormRow>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button variant="primary" loading={form.submitting} onClick={async () => {
            form.submitting = true; render();
            try {
              const json = await window.ociServices.network.createPublicIp({
                tenantId,
                compartmentId: overview?.rootCompartmentId || undefined,
                displayName: form.displayName.trim() || undefined,
                privateIpId: form.privateIpId.trim() || undefined,
              });
              unwrap(json, tr('net.createIpFail'));
              shell.closeModal();
              shell.showToast(tr('net.createIpOk'), { kind: 'success' });
              loadOverview();
            } catch (e) {
              form.submitting = false; render();
              shell.showToast(e.message || tr('net.createIpFail'), { kind: 'error' });
            }
          }}>{tr('net.confirmApply')}</Button>
        </div>
      ),
    });
    render();
  };

  // ── 弹窗：编辑保留公网 IP（改名 / 绑定 / 解绑） ──
  const openEditPublicIpModal = (ip) => {
    const form = { displayName: ip.displayName || '', privateIpId: ip.assignedEntityId || '', unassign: false, submitting: false };
    const render = () => shell.openModal({
      title: tr('net.editIpTitle', ip.ipAddress),
      subtitle: ip.id,
      icon: 'edit-3',
      iconColor: 'var(--info)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
          <FormRow label={tr('net.displayName')}>
            <TextInput value={form.displayName} onChange={v => { form.displayName = v; render(); }} />
          </FormRow>
          <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12, color: 'var(--fg-1)', cursor: 'pointer' }}>
            <input type="checkbox" checked={form.unassign} onChange={e => { form.unassign = e.target.checked; render(); }} />
            <span>{tr('net.unassignOpt')}</span>
          </label>
          {!form.unassign && (
            <FormRow label={tr('net.bindPrivateIpLabel')}>
              <TextInput value={form.privateIpId} onChange={v => { form.privateIpId = v; render(); }} placeholder="ocid1.privateip.oc1..." mono />
            </FormRow>
          )}
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button variant="primary" loading={form.submitting} onClick={async () => {
            form.submitting = true; render();
            try {
              const json = await window.ociServices.network.updatePublicIp({
                tenantId,
                publicIpId: ip.id,
                displayName: form.displayName.trim() || undefined,
                privateIpId: !form.unassign && form.privateIpId.trim() ? form.privateIpId.trim() : undefined,
                unassign: form.unassign,
              });
              unwrap(json, tr('net.updateIpFail'));
              shell.closeModal();
              shell.showToast(tr('net.updateIpOk'), { kind: 'success' });
              loadOverview();
            } catch (e) {
              form.submitting = false; render();
              shell.showToast(e.message || tr('net.updateIpFail'), { kind: 'error' });
            }
          }}>{tr('net.save')}</Button>
        </div>
      ),
    });
    render();
  };

  // ── VCN 下钻弹窗：新建子网 / 新增路由规则 / 新增安全规则 / 新建网关 ──
  const openCreateSubnetModal = () => {
    if (!vcnDetail?.vcn) return;
    const rts = vcnDetail.routeTables || [];
    const sls = vcnDetail.securityLists || [];
    const form = {
      displayName: '',
      cidrBlock: '10.0.1.0/24',
      prohibitPublicIpOnVnic: false,
      routeTableId: vcnDetail.vcn.defaultRouteTableId || rts[0]?.id || '',
      securityListId: vcnDetail.vcn.defaultSecurityListId || sls[0]?.id || '',
      dnsLabel: '',
      submitting: false,
    };
    const render = () => shell.openModal({
      title: tr('net.createSubnetTitle'),
      subtitle: `${vcnDetail.vcn.displayName} (${vcnDetail.vcn.cidrBlock})`,
      icon: 'layers',
      iconColor: 'var(--accent)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 12 }}>
          <FormRow label={tr('net.subnetName')} required>
            <TextInput value={form.displayName} onChange={v => { form.displayName = v; render(); }} placeholder="app-subnet" />
          </FormRow>
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
            <FormRow label={tr('net.cidrBlock')} required>
              <TextInput value={form.cidrBlock} onChange={v => { form.cidrBlock = v; render(); }} placeholder="10.0.1.0/24" mono />
            </FormRow>
            <FormRow label={tr('net.dnsLabel')}>
              <TextInput value={form.dnsLabel} onChange={v => { form.dnsLabel = v; render(); }} placeholder="appsub" mono />
            </FormRow>
          </div>
          <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12, color: 'var(--fg-1)', cursor: 'pointer' }}>
            <input type="checkbox" checked={form.prohibitPublicIpOnVnic} onChange={e => { form.prohibitPublicIpOnVnic = e.target.checked; render(); }} />
            <span>{tr('net.privateSubnetOpt')}</span>
          </label>
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
            <FormRow label={tr('net.routeTable')}>
              <CustomDropdown value={form.routeTableId} onChange={v => { form.routeTableId = v; render(); }} height={34} width="100%">
                {rts.map(r => <option key={r.id} value={r.id}>{r.displayName}</option>)}
              </CustomDropdown>
            </FormRow>
            <FormRow label={tr('net.securityList')}>
              <CustomDropdown value={form.securityListId} onChange={v => { form.securityListId = v; render(); }} height={34} width="100%">
                {sls.map(s => <option key={s.id} value={s.id}>{s.displayName}</option>)}
              </CustomDropdown>
            </FormRow>
          </div>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button variant="primary" loading={form.submitting} onClick={async () => {
            if (!form.displayName.trim()) { shell.showToast(tr('net.subnetNameWarn'), { kind: 'warning' }); return; }
            form.submitting = true; render();
            try {
              const json = await window.ociServices.network.createSubnet({
                tenantId,
                vcnId: vcnDetail.vcn.id,
                compartmentId: vcnDetail.vcn.compartmentId || undefined,
                displayName: form.displayName.trim(),
                cidrBlock: form.cidrBlock.trim(),
                prohibitPublicIpOnVnic: form.prohibitPublicIpOnVnic,
                routeTableId: form.routeTableId || undefined,
                securityListId: form.securityListId || undefined,
                dnsLabel: form.dnsLabel.trim() || undefined,
              });
              unwrap(json, tr('net.createSubnetFail'));
              shell.closeModal();
              shell.showToast(tr('net.createSubnetOk'), { kind: 'success' });
              loadVcnDetail(activeVcn);
            } catch (e) {
              form.submitting = false; render();
              shell.showToast(e.message || tr('net.createSubnetFail'), { kind: 'error' });
            }
          }}>{tr('net.createSubnetBtn')}</Button>
        </div>
      ),
    });
    render();
  };

  const openAddRouteRuleModal = (rt) => {
    const gatewayOpts = [
      ...(vcnDetail?.internetGateways || []).map(g => ({ id: g.id, label: `[IGW] ${g.displayName}` })),
      ...(vcnDetail?.natGateways || []).map(g => ({ id: g.id, label: `[NAT] ${g.displayName}` })),
      ...(vcnDetail?.serviceGateways || []).map(g => ({ id: g.id, label: `[SGW] ${g.displayName}` })),
    ];
    const form = {
      destination: '0.0.0.0/0',
      destinationType: 'CIDR_BLOCK',
      networkEntityId: gatewayOpts[0]?.id || '',
      description: '',
      submitting: false,
    };
    const render = () => shell.openModal({
      title: tr('net.addRouteTitle', rt.displayName),
      icon: 'git-branch',
      iconColor: 'var(--info)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 12 }}>
          <FormRow label={tr('net.destCidr')} required>
            <TextInput value={form.destination} onChange={v => { form.destination = v; render(); }} placeholder="0.0.0.0/0" mono />
          </FormRow>
          <FormRow label={tr('net.targetGateway')} required>
            {gatewayOpts.length > 0 ? (
              <CustomDropdown value={form.networkEntityId} onChange={v => { form.networkEntityId = v; render(); }} height={34} width="100%">
                {gatewayOpts.map(g => <option key={g.id} value={g.id}>{g.label}</option>)}
              </CustomDropdown>
            ) : (
              <TextInput value={form.networkEntityId} onChange={v => { form.networkEntityId = v; render(); }} placeholder={tr('net.gatewayOcidPh')} mono />
            )}
          </FormRow>
          <FormRow label={tr('net.remark')}>
            <TextInput value={form.description} onChange={v => { form.description = v; render(); }} placeholder="Default Internet route" />
          </FormRow>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button variant="primary" loading={form.submitting} onClick={async () => {
            form.submitting = true; render();
            try {
              const json = await window.ociServices.network.mutateRouteRule({
                tenantId, routeTableId: rt.id, action: 'add',
                destination: form.destination.trim(),
                destinationType: form.destinationType,
                networkEntityId: form.networkEntityId.trim(),
                description: form.description.trim() || undefined,
              });
              unwrap(json, tr('net.addRouteFail'));
              shell.closeModal();
              shell.showToast(tr('net.routeUpdatedOk'), { kind: 'success' });
              loadVcnDetail(activeVcn);
            } catch (e) {
              form.submitting = false; render();
              shell.showToast(e.message || tr('net.addRouteFail'), { kind: 'error' });
            }
          }}>{tr('net.addRuleBtn')}</Button>
        </div>
      ),
    });
    render();
  };

  const openAddSecurityRuleModal = (sl, direction) => {
    const isEgress = direction === 'egress';
    const form = { cidr: '0.0.0.0/0', protocol: 'TCP', portMin: '443', portMax: '443', isStateless: false, description: '', submitting: false };
    const render = () => shell.openModal({
      title: isEgress ? tr('net.addEgressTitle', sl.displayName) : tr('net.addIngressTitle', sl.displayName),
      icon: 'shield',
      iconColor: isEgress ? 'var(--orange)' : 'var(--accent)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 12 }}>
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
            <FormRow label={isEgress ? tr('net.egressCidr') : tr('net.ingressCidr')} required>
              <TextInput value={form.cidr} onChange={v => { form.cidr = v; render(); }} placeholder="0.0.0.0/0" mono />
            </FormRow>
            <FormRow label={tr('net.protocol')}>
              <CustomDropdown value={form.protocol} onChange={v => { form.protocol = v; render(); }} height={34} width="100%">
                <option value="TCP">TCP (6)</option>
                <option value="UDP">UDP (17)</option>
                <option value="ICMP">ICMP (1)</option>
                <option value="all">All Protocols</option>
              </CustomDropdown>
            </FormRow>
          </div>
          {(form.protocol === 'TCP' || form.protocol === 'UDP') && (
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <FormRow label={tr('net.portMinLabel')}>
                <TextInput type="number" value={form.portMin} onChange={v => { form.portMin = v; render(); }} placeholder="80" />
              </FormRow>
              <FormRow label={tr('net.portMaxLabel')}>
                <TextInput type="number" value={form.portMax} onChange={v => { form.portMax = v; render(); }} placeholder="80" />
              </FormRow>
            </div>
          )}
          <FormRow label={tr('net.remark')}>
            <TextInput value={form.description} onChange={v => { form.description = v; render(); }} placeholder="Allow HTTPS" />
          </FormRow>
          <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12, color: 'var(--fg-1)', cursor: 'pointer' }}>
            <input type="checkbox" checked={form.isStateless} onChange={e => { form.isStateless = e.target.checked; render(); }} />
            <span>{tr('net.statelessOpt')}</span>
          </label>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button variant="primary" loading={form.submitting} onClick={async () => {
            form.submitting = true; render();
            try {
              const json = await window.ociServices.network.mutateSecurityListRule({
                tenantId,
                securityListId: sl.id,
                direction,
                action: 'add',
                cidr: form.cidr.trim() || '0.0.0.0/0',
                protocol: form.protocol,
                portMin: form.portMin ? Number(form.portMin) : undefined,
                portMax: form.portMax ? Number(form.portMax) : undefined,
                isStateless: form.isStateless,
                description: form.description.trim() || undefined,
              });
              unwrap(json, tr('net.addSecRuleFail'));
              shell.closeModal();
              shell.showToast(tr('net.secRuleUpdatedOk'), { kind: 'success' });
              loadVcnDetail(activeVcn);
            } catch (e) {
              form.submitting = false; render();
              shell.showToast(e.message || tr('net.addSecRuleFail'), { kind: 'error' });
            }
          }}>{tr('net.addRuleBtn')}</Button>
        </div>
      ),
    });
    render();
  };

  const openCreateGatewayModal = (type) => {
    if (!vcnDetail?.vcn) return;
    const isIgw = type === 'igw';
    const form = { displayName: `${vcnDetail.vcn.displayName}-${type}`, submitting: false };
    const render = () => shell.openModal({
      title: isIgw ? tr('net.createIgwTitle') : tr('net.createNatTitle'),
      icon: 'globe',
      iconColor: 'var(--cyan)',
      size: 'sm',
      body: (
        <div style={{ padding: 20 }}>
          <FormRow label={tr('net.gatewayName')} required>
            <TextInput value={form.displayName} onChange={v => { form.displayName = v; render(); }} />
          </FormRow>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button variant="primary" loading={form.submitting} onClick={async () => {
            form.submitting = true; render();
            try {
              const json = isIgw
                ? await window.ociServices.network.mutateInternetGateway({
                    tenantId, vcnId: vcnDetail.vcn.id, compartmentId: vcnDetail.vcn.compartmentId,
                    action: 'create', displayName: form.displayName.trim(), isEnabled: true,
                  })
                : await window.ociServices.network.mutateNatGateway({
                    tenantId, vcnId: vcnDetail.vcn.id, compartmentId: vcnDetail.vcn.compartmentId,
                    action: 'create', displayName: form.displayName.trim(),
                  });
              unwrap(json, tr('net.createGwFail'));
              shell.closeModal();
              shell.showToast(tr('net.createGwOk'), { kind: 'success' });
              loadVcnDetail(activeVcn);
            } catch (e) {
              form.submitting = false; render();
              shell.showToast(e.message || tr('net.createGwFail'), { kind: 'error' });
            }
          }}>{tr('net.confirmCreate')}</Button>
        </div>
      ),
    });
    render();
  };

  // ── 视图 2：VCN 全栈下钻 ──
  if (activeVcn) {
    const vcn = vcnDetail?.vcn || activeVcn;
    const subnets = vcnDetail?.subnets || [];
    const routeTables = vcnDetail?.routeTables || [];
    const securityLists = vcnDetail?.securityLists || [];
    const igws = vcnDetail?.internetGateways || [];
    const nats = vcnDetail?.natGateways || [];
    const sgws = vcnDetail?.serviceGateways || [];
    const nsgs = vcnDetail?.nsgs || [];
    const dhcpOptions = vcnDetail?.dhcpOptions || [];

    const dTabs = [
      { id: 'subnets', label: tr('net.tabSubnets', subnets.length) },
      { id: 'routeTables', label: tr('net.tabRouteTables', routeTables.length) },
      { id: 'securityLists', label: tr('net.tabSecurityLists', securityLists.length) },
      { id: 'gateways', label: tr('net.tabGateways', igws.length + nats.length + sgws.length) },
      { id: 'nsgDhcp', label: `NSG & DHCP (${nsgs.length}/${dhcpOptions.length})` },
    ];

    return (
      <div style={{ display: 'flex', flexDirection: 'column', flex: 1, minHeight: 0, gap: 12 }}>
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 10 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            <Button size="sm" variant="outline" icon="arrow-left" onClick={() => { setActiveVcn(null); setVcnDetail(null); }}>
              {tr('net.backOverview')}
            </Button>
            <div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <h1 style={{ margin: 0, fontSize: 17, fontWeight: 700, color: 'var(--fg-0)' }}>{vcn.displayName}</h1>
                <span className="mono" style={{ fontSize: 11, padding: '2px 7px', borderRadius: 6, background: 'var(--accent-soft)', color: 'var(--accent)' }}>
                  {vcn.cidrBlock}
                </span>
              </div>
              <div className="mono" style={{ fontSize: 11, color: 'var(--fg-3)' }}>{vcn.vcnDomainName || vcn.id}</div>
            </div>
          </div>
          <div style={{ display: 'flex', gap: 8 }}>
            <Button size="sm" variant="outline" icon="copy" onClick={() => copyText(vcn.id, tr('net.copiedVcnOcid'))}>{tr('net.copyOcid')}</Button>
            <Button size="sm" variant="outline" icon="refresh-cw" loading={detailLoading} onClick={() => loadVcnDetail(activeVcn, true)}>{tr('net.refresh')}</Button>
          </div>
        </div>

        <div style={{
          flex: 1, minHeight: 340, display: 'flex', flexDirection: 'column',
          background: 'var(--bg-1)', border: '1px solid var(--border)', borderRadius: 'var(--radius)', overflow: 'hidden',
        }}>
          <div style={{
            padding: '10px 14px', borderBottom: '1px solid var(--border)',
            display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 8,
          }}>
            <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
              {dTabs.map(t => {
                const active = detailTab === t.id;
                return (
                  <button key={t.id} type="button" onClick={() => setDetailTab(t.id)} style={{
                    padding: '6px 12px', borderRadius: 7, fontSize: 12, cursor: 'pointer', fontFamily: 'inherit',
                    fontWeight: active ? 600 : 500,
                    background: active ? 'var(--accent-soft)' : 'var(--bg-2)',
                    color: active ? 'var(--accent)' : 'var(--fg-2)',
                    border: `1px solid ${active ? 'var(--accent)' : 'var(--border)'}`,
                  }}>{t.label}</button>
                );
              })}
            </div>
            {detailTab === 'subnets' && (
              <Button size="xs" variant="primary" icon="plus" disabled={!canManage} onClick={openCreateSubnetModal}>{tr('net.newSubnetBtn')}</Button>
            )}
            {detailTab === 'gateways' && (
              <div style={{ display: 'flex', gap: 6 }}>
                <Button size="xs" variant="outline" icon="plus" disabled={!canManage} onClick={() => openCreateGatewayModal('igw')}>{tr('net.createIgwBtn')}</Button>
                <Button size="xs" variant="outline" icon="plus" disabled={!canManage} onClick={() => openCreateGatewayModal('nat')}>{tr('net.createNatBtn')}</Button>
              </div>
            )}
          </div>

          <div style={{ flex: 1, overflow: 'auto', padding: 14 }}>
            {detailLoading && !vcnDetail ? (
              <div style={{ padding: 40, textAlign: 'center', color: 'var(--fg-3)' }}>{tr('net.loadingDetail')}</div>
            ) : detailTab === 'subnets' ? (
              <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
                <thead>
                  <tr style={{ background: 'var(--bg-2)', color: 'var(--fg-3)', borderBottom: '1px solid var(--border)' }}>
                    <th style={{ textAlign: 'left', padding: '8px 12px' }}>{tr('net.colSubnetName')}</th>
                    <th style={{ textAlign: 'left', padding: '8px 12px' }}>{tr('net.colCidrType')}</th>
                    <th style={{ textAlign: 'left', padding: '8px 12px' }}>{tr('net.colRtSl')}</th>
                    <th style={{ textAlign: 'right', padding: '8px 12px', width: 90 }}>{tr('net.colActions')}</th>
                  </tr>
                </thead>
                <tbody>
                  {subnets.length === 0 ? (
                    <tr><td colSpan={4} style={{ padding: 28, textAlign: 'center', color: 'var(--fg-3)' }}>{tr('net.emptySubnets')}</td></tr>
                  ) : subnets.map(sub => (
                    <tr key={sub.id} style={{ borderBottom: '1px solid var(--border)' }}>
                      <td style={{ padding: '9px 12px' }}>
                        <div style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{sub.displayName}</div>
                        <div className="mono" style={{ fontSize: 10.5, color: 'var(--fg-3)' }}>{sub.subnetDomainName || sub.id}</div>
                      </td>
                      <td style={{ padding: '9px 12px' }}>
                        <span className="mono" style={{ color: 'var(--fg-0)' }}>{sub.cidrBlock}</span>
                        <span style={{
                          marginLeft: 6, fontSize: 10, padding: '1px 6px', borderRadius: 999, fontWeight: 600,
                          background: sub.accessType === 'PRIVATE' ? 'var(--info-soft)' : 'var(--success-soft)',
                          color: sub.accessType === 'PRIVATE' ? 'var(--info)' : 'var(--success)',
                        }}>{sub.accessType}</span>
                      </td>
                      <td style={{ padding: '9px 12px', fontSize: 11.5, color: 'var(--fg-2)' }}>
                        <div>RT: {sub.routeTableName || '—'}</div>
                        <div>SL: {(sub.securityListNames || []).join(', ') || '—'}</div>
                      </td>
                      <td style={{ padding: '9px 12px', textAlign: 'right' }}>
                        <Button size="xs" variant="danger" disabled={!canManage} onClick={() => confirmAndRun(
                          tr('net.deleteSubnetTitle'), tr('net.deleteSubnetConfirm', sub.displayName),
                          () => window.ociServices.network.deleteSubnet({ tenantId, subnetId: sub.id }),
                          tr('net.deleteSubnetOk'), true
                        )}>{tr('net.deleteBtn')}</Button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            ) : detailTab === 'routeTables' ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
                {routeTables.map(rt => (
                  <div key={rt.id} style={{ border: '1px solid var(--border)', borderRadius: 8, overflow: 'hidden' }}>
                    <div style={{
                      padding: '9px 12px', background: 'var(--bg-2)', borderBottom: '1px solid var(--border)',
                      display: 'flex', alignItems: 'center', justifyContent: 'space-between',
                    }}>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                        <span style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{rt.displayName}</span>
                        {rt.isDefault && <span style={{ fontSize: 10, padding: '1px 6px', borderRadius: 999, background: 'var(--accent-soft)', color: 'var(--accent)' }}>{tr('net.defaultTag')}</span>}
                      </div>
                      <Button size="xs" variant="outline" icon="plus" disabled={!canManage} onClick={() => openAddRouteRuleModal(rt)}>{tr('net.newRuleBtn')}</Button>
                    </div>
                    <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
                      <tbody>
                        {(rt.routeRules || []).length === 0 ? (
                          <tr><td style={{ padding: 14, color: 'var(--fg-3)', textAlign: 'center' }}>{tr('net.emptyRoutes')}</td></tr>
                        ) : rt.routeRules.map(rule => (
                          <tr key={rule.index} style={{ borderTop: '1px solid var(--border)' }}>
                            <td className="mono" style={{ padding: '8px 12px', color: 'var(--fg-0)', width: 170 }}>{rule.destination}</td>
                            <td style={{ padding: '8px 12px', color: 'var(--fg-2)' }}>
                              <span style={{ fontSize: 10.5, padding: '1px 6px', borderRadius: 4, background: 'var(--info-soft)', color: 'var(--info)', marginRight: 6 }}>{rule.networkEntityType}</span>
                              {rule.networkEntityName || rule.networkEntityId}
                            </td>
                            <td style={{ padding: '8px 12px', color: 'var(--fg-3)' }}>{rule.description || '—'}</td>
                            <td style={{ padding: '8px 12px', textAlign: 'right', width: 80 }}>
                              <Button size="xs" variant="danger" disabled={!canManage} onClick={() => confirmAndRun(
                                tr('net.deleteRouteTitle'), tr('net.deleteRouteConfirm', rule.destination),
                                () => window.ociServices.network.mutateRouteRule({ tenantId, routeTableId: rt.id, action: 'delete', ruleIndex: rule.index }),
                                tr('net.deleteRouteOk'), true
                              )}>{tr('net.deleteBtn')}</Button>
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                ))}
              </div>
            ) : detailTab === 'securityLists' ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
                {securityLists.map(sl => (
                  <div key={sl.id} style={{ border: '1px solid var(--border)', borderRadius: 8, overflow: 'hidden' }}>
                    <div style={{
                      padding: '9px 12px', background: 'var(--bg-2)', borderBottom: '1px solid var(--border)',
                      display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 8,
                    }}>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                        <span style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{sl.displayName}</span>
                        {sl.isDefault && <span style={{ fontSize: 10, padding: '1px 6px', borderRadius: 999, background: 'var(--accent-soft)', color: 'var(--accent)' }}>{tr('net.defaultTag')}</span>}
                      </div>
                      <div style={{ display: 'flex', gap: 6 }}>
                        <Button size="xs" variant="outline" icon="plus" disabled={!canManage} onClick={() => openAddSecurityRuleModal(sl, 'ingress')}>{tr('net.addIngressBtn')}</Button>
                        <Button size="xs" variant="outline" icon="plus" disabled={!canManage} onClick={() => openAddSecurityRuleModal(sl, 'egress')}>{tr('net.addEgressBtn')}</Button>
                      </div>
                    </div>
                    <div style={{ padding: 12, display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
                      {[
                        { dir: 'ingress', title: tr('net.ingressRulesCount', (sl.ingressSecurityRules || []).length), rules: sl.ingressSecurityRules || [] },
                        { dir: 'egress', title: tr('net.egressRulesCount', (sl.egressSecurityRules || []).length), rules: sl.egressSecurityRules || [] },
                      ].map(block => (
                        <div key={block.dir} style={{ border: '1px solid var(--border)', borderRadius: 6, overflow: 'hidden' }}>
                          <div style={{ padding: '6px 10px', background: 'var(--bg-2)', fontSize: 11.5, fontWeight: 600, color: 'var(--fg-1)' }}>{block.title}</div>
                          {block.rules.length === 0 ? (
                            <div style={{ padding: 14, fontSize: 11.5, color: 'var(--fg-3)', textAlign: 'center' }}>{tr('net.noRules')}</div>
                          ) : block.rules.map(r => (
                            <div key={r.index} style={{
                              padding: '7px 10px', borderTop: '1px solid var(--border)',
                              display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8, fontSize: 11.5,
                            }}>
                              <div style={{ minWidth: 0 }}>
                                <span className="mono" style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{r.protocolLabel}</span>
                                <span className="mono" style={{ marginLeft: 6, color: 'var(--accent)' }}>{r.portRange}</span>
                                <span className="mono" style={{ marginLeft: 6, color: 'var(--fg-2)' }}>{r.source || r.destination}</span>
                                {r.description && <div style={{ fontSize: 10.5, color: 'var(--fg-3)' }}>{r.description}</div>}
                              </div>
                              <Button size="xs" variant="danger" disabled={!canManage} onClick={() => confirmAndRun(
                                tr('net.deleteSecRuleTitle'), tr('net.deleteSecRuleConfirm', block.dir === 'ingress'),
                                () => window.ociServices.network.mutateSecurityListRule({ tenantId, securityListId: sl.id, direction: block.dir, action: 'delete', ruleIndex: r.index }),
                                tr('net.deleteSecRuleOk'), true
                              )}>{tr('net.deleteShort')}</Button>
                            </div>
                          ))}
                        </div>
                      ))}
                    </div>
                  </div>
                ))}
              </div>
            ) : detailTab === 'gateways' ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
                <div style={{ border: '1px solid var(--border)', borderRadius: 8, padding: 12 }}>
                  <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--fg-0)', marginBottom: 8 }}>{tr('net.igwHeader', igws.length)}</div>
                  {igws.length === 0 ? <div style={{ fontSize: 12, color: 'var(--fg-3)' }}>{tr('net.emptyIgw')}</div> : igws.map(g => (
                    <div key={g.id} style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: '7px 0', borderTop: '1px solid var(--border)' }}>
                      <div>
                        <span style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{g.displayName}</span>
                        <span style={{
                          marginLeft: 8, fontSize: 10.5, padding: '1px 7px', borderRadius: 999, fontWeight: 600,
                          background: g.isEnabled ? 'var(--success-soft)' : 'var(--orange-soft)',
                          color: g.isEnabled ? 'var(--success)' : 'var(--orange)',
                        }}>{g.isEnabled ? tr('net.enabledTag') : tr('net.disabledTag')}</span>
                      </div>
                      <div style={{ display: 'flex', gap: 6 }}>
                        <Button size="xs" variant="outline" disabled={!canManage} onClick={async () => {
                          try {
                            unwrap(await window.ociServices.network.mutateInternetGateway({ tenantId, gatewayId: g.id, action: 'toggle', isEnabled: !g.isEnabled }), tr('net.toggleFail'));
                            shell.showToast(tr('net.igwUpdatedOk'), { kind: 'success' });
                            loadVcnDetail(activeVcn);
                          } catch (e) { shell.showToast(e.message || tr('net.toggleFail'), { kind: 'error' }); }
                        }}>{g.isEnabled ? tr('net.disableBtn') : tr('net.enableBtn')}</Button>
                        <Button size="xs" variant="danger" disabled={!canManage} onClick={() => confirmAndRun(
                          tr('net.deleteIgwTitle'), tr('net.deleteIgwConfirm', g.displayName),
                          () => window.ociServices.network.mutateInternetGateway({ tenantId, gatewayId: g.id, action: 'delete' }),
                          tr('net.deleteIgwOk'), true
                        )}>{tr('net.deleteBtn')}</Button>
                      </div>
                    </div>
                  ))}
                </div>

                <div style={{ border: '1px solid var(--border)', borderRadius: 8, padding: 12 }}>
                  <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--fg-0)', marginBottom: 8 }}>{tr('net.natHeader', nats.length)}</div>
                  {nats.length === 0 ? <div style={{ fontSize: 12, color: 'var(--fg-3)' }}>{tr('net.emptyNat')}</div> : nats.map(g => (
                    <div key={g.id} style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: '7px 0', borderTop: '1px solid var(--border)' }}>
                      <div>
                        <span style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{g.displayName}</span>
                        <span className="mono" style={{ marginLeft: 8, fontSize: 11.5, color: 'var(--cyan)' }}>{g.natIp || '—'}</span>
                      </div>
                      <Button size="xs" variant="danger" disabled={!canManage} onClick={() => confirmAndRun(
                        tr('net.deleteNatTitle'), tr('net.deleteNatConfirm', g.displayName),
                        () => window.ociServices.network.mutateNatGateway({ tenantId, gatewayId: g.id, action: 'delete' }),
                        tr('net.deleteNatOk'), true
                      )}>{tr('net.deleteBtn')}</Button>
                    </div>
                  ))}
                </div>

                <div style={{ border: '1px solid var(--border)', borderRadius: 8, padding: 12 }}>
                  <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--fg-0)', marginBottom: 8 }}>{tr('net.sgwHeader', sgws.length)}</div>
                  {sgws.length === 0 ? <div style={{ fontSize: 12, color: 'var(--fg-3)' }}>{tr('net.emptySgw')}</div> : sgws.map(g => (
                    <div key={g.id} style={{ padding: '7px 0', borderTop: '1px solid var(--border)', fontSize: 12 }}>
                      <span style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{g.displayName}</span>
                      <span style={{ marginLeft: 8, color: 'var(--fg-2)' }}>{(g.services || []).join(', ') || '—'}</span>
                    </div>
                  ))}
                </div>
              </div>
            ) : (
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 14 }}>
                <div style={{ border: '1px solid var(--border)', borderRadius: 8, padding: 12 }}>
                  <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--fg-0)', marginBottom: 8 }}>{tr('net.nsgHeader', nsgs.length)}</div>
                  {nsgs.length === 0 ? <div style={{ fontSize: 12, color: 'var(--fg-3)' }}>{tr('net.emptyNsg')}</div> : nsgs.map(n => (
                    <div key={n.id} style={{ padding: '8px 0', borderTop: '1px solid var(--border)' }}>
                      <div style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{tr('net.nsgRuleCount', n.displayName, n.ruleCount)}</div>
                      <div className="mono" style={{ fontSize: 10.5, color: 'var(--fg-3)' }}>{n.id}</div>
                    </div>
                  ))}
                </div>
                <div style={{ border: '1px solid var(--border)', borderRadius: 8, padding: 12 }}>
                  <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--fg-0)', marginBottom: 8 }}>{tr('net.dhcpHeader', dhcpOptions.length)}</div>
                  {dhcpOptions.length === 0 ? <div style={{ fontSize: 12, color: 'var(--fg-3)' }}>{tr('net.emptyDhcp')}</div> : dhcpOptions.map(d => (
                    <div key={d.id} style={{ padding: '8px 0', borderTop: '1px solid var(--border)' }}>
                      <div style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{d.displayName} {d.isDefault ? tr('net.defaultParens') : ''}</div>
                      <div style={{ fontSize: 11.5, color: 'var(--fg-2)', marginTop: 2 }}>{(d.options || []).join(' · ') || '—'}</div>
                    </div>
                  ))}
                </div>
              </div>
            )}
          </div>
        </div>
      </div>
    );
  }

  // ── 视图 1：租户网络总览（VCN + 保留公网 IP） ──
  return (
    <div style={{ display: 'flex', flexDirection: 'column', flex: 1, minHeight: 0, gap: 12 }}>
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 10 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <div style={{
            width: 34, height: 34, borderRadius: 9,
            background: 'var(--accent-soft)', color: 'var(--accent)',
            display: 'flex', alignItems: 'center', justifyContent: 'center',
          }}>
            <Icon name="network" size={18} />
          </div>
          <div>
            <h1 style={{ margin: 0, fontSize: 'var(--page-title-size)', fontWeight: 'var(--page-title-weight)', color: 'var(--fg-0)' }}>
              {tr('net.title')}
            </h1>
            <div style={{ fontSize: 12, color: 'var(--fg-2)' }}>
              {tr('net.subtitle')}
            </div>
          </div>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
          <CustomDropdown
            value={tenantId}
            onChange={v => setTenantId(v)}
            height={32}
            width="240px"
            searchable={tenants.length > 5}
          >
            <option value="">{tr('net.selectTenant')}</option>
            {tenants.map(t => (
              <option key={t.id} value={t.id}>
                {(t.tenancyName || t.name || t.userName || `#${t.id}`)} ({t.region || '-'})
              </option>
            ))}
          </CustomDropdown>
          <Button variant="outline" size="sm" icon="globe" disabled={!overview || !canManage} onClick={openCreatePublicIpModal}>
            {tr('net.applyIpBtn')}
          </Button>
          <Button variant="primary" size="sm" icon="plus" disabled={!overview || !canManage} onClick={openCreateVcnModal}>
            {tr('net.createVcnBtn')}
          </Button>
          <Button variant="outline" size="sm" icon="refresh-cw" loading={loading} onClick={() => loadOverview(true)}>
            {tr('common.refresh')}
          </Button>
        </div>
      </div>

      {errorMsg && (
        <div role="alert" style={{
          padding: '10px 14px', borderRadius: 8,
          background: 'var(--danger-soft)', border: '1px solid var(--danger)',
          color: 'var(--danger)', fontSize: 12, display: 'flex', alignItems: 'flex-start', gap: 8,
          maxWidth: '100%', overflow: 'hidden',
        }}>
          <Icon name="alert-circle" size={15} style={{ flexShrink: 0, marginTop: 1 }} />
          <span style={{ minWidth: 0, flex: 1, wordBreak: 'break-word', overflowWrap: 'anywhere' }}>{errorMsg}</span>
        </div>
      )}

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, minmax(0, 1fr))', gap: 12 }}>
        {[
          { label: tr('net.kpiVcn'), val: summary.vcnCount, sub: tr('net.kpiVcnSub', summary.routeTableCount, summary.securityListCount), color: 'var(--accent)' },
          { label: tr('net.kpiSubnets'), val: summary.subnetCount, sub: tr('net.kpiRegion', overview?.region || '—'), color: 'var(--cyan)' },
          { label: tr('net.kpiGwNsg'), val: summary.gatewayCount, sub: `IGW ${summary.internetGatewayCount} · NAT ${summary.natGatewayCount} · NSG ${summary.nsgCount}`, color: 'var(--info)' },
          { label: tr('net.kpiPublicIp'), val: summary.publicIpCount, sub: tr('net.kpiPublicIpSub'), color: 'var(--violet)' },
        ].map((k, idx) => (
          <div key={idx} style={{ padding: '12px 14px', borderRadius: 'var(--radius)', background: 'var(--bg-1)', border: '1px solid var(--border)' }}>
            <div style={{ fontSize: 11, color: 'var(--fg-2)' }}>{k.label}</div>
            <div className="num" style={{ fontSize: 20, fontWeight: 700, color: k.color, marginTop: 4 }}>{k.val}</div>
            <div style={{ fontSize: 11, color: 'var(--fg-3)', marginTop: 4 }}>{k.sub}</div>
          </div>
        ))}
      </div>

      <div style={{
        flex: 1, minHeight: 340, display: 'flex', flexDirection: 'column',
        background: 'var(--bg-1)', border: '1px solid var(--border)', borderRadius: 'var(--radius)', overflow: 'hidden',
      }}>
        <div style={{ padding: '10px 14px', borderBottom: '1px solid var(--border)', display: 'flex', gap: 6 }}>
          {[
            { id: 'vcns', label: tr('net.tabVcns', vcns.length) },
            { id: 'publicIps', label: tr('net.tabPublicIps', publicIps.length) },
          ].map(t => {
            const active = overviewTab === t.id;
            return (
              <button key={t.id} type="button" onClick={() => setOverviewTab(t.id)} style={{
                padding: '6px 12px', borderRadius: 7, fontSize: 12, cursor: 'pointer', fontFamily: 'inherit',
                fontWeight: active ? 600 : 500,
                background: active ? 'var(--accent-soft)' : 'var(--bg-2)',
                color: active ? 'var(--accent)' : 'var(--fg-2)',
                border: `1px solid ${active ? 'var(--accent)' : 'var(--border)'}`,
              }}>{t.label}</button>
            );
          })}
        </div>

        <div style={{ flex: 1, overflow: 'auto' }}>
          {overviewTab === 'vcns' ? (
            <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
              <thead>
                <tr style={{ background: 'var(--bg-2)', color: 'var(--fg-3)', borderBottom: '1px solid var(--border)' }}>
                  <th style={{ textAlign: 'left', padding: '9px 14px' }}>{tr('net.colVcnName')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px' }}>{tr('net.cidrBlock')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px' }}>{tr('net.colResStats')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px', width: 100 }}>{tr('net.colState')}</th>
                  <th style={{ textAlign: 'right', padding: '9px 14px', width: 180 }}>{tr('net.colActions')}</th>
                </tr>
              </thead>
              <tbody>
                {vcns.length === 0 ? (
                  <tr><td colSpan={5} style={{ padding: 36, textAlign: 'center', color: 'var(--fg-3)' }}>{loading ? tr('net.loading') : tr('net.emptyVcns')}</td></tr>
                ) : vcns.map(v => (
                  <tr key={v.id} style={{ borderBottom: '1px solid var(--border)' }}>
                    <td style={{ padding: '10px 14px' }}>
                      <div style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{v.displayName}</div>
                      <div className="mono" style={{ fontSize: 10.5, color: 'var(--fg-3)' }}>{v.vcnDomainName || v.id}</div>
                    </td>
                    <td className="mono" style={{ padding: '10px 14px', color: 'var(--fg-1)' }}>
                      {(v.cidrBlocks || [v.cidrBlock]).filter(Boolean).join(', ')}
                    </td>
                    <td style={{ padding: '10px 14px', fontSize: 11.5, color: 'var(--fg-2)' }}>
                      {tr('net.vcnStatsLine', v.subnetCount, v.routeTableCount, v.securityListCount, v.gatewayCount)}
                    </td>
                    <td style={{ padding: '10px 14px' }}>
                      <span style={{ fontSize: 10.5, padding: '2px 7px', borderRadius: 999, background: 'var(--success-soft)', color: 'var(--success)', fontWeight: 600 }}>
                        {v.lifecycleState || 'AVAILABLE'}
                      </span>
                    </td>
                    <td style={{ padding: '10px 14px', textAlign: 'right' }}>
                      <div style={{ display: 'inline-flex', gap: 6 }}>
                        <Button size="xs" variant="primary" onClick={() => { setActiveVcn(v); setDetailTab('subnets'); loadVcnDetail(v); }}>{tr('net.manageBtn')}</Button>
                        <Button size="xs" variant="danger" disabled={!canManage} onClick={() => confirmAndRun(
                          tr('net.deleteVcnTitle'), tr('net.deleteVcnConfirm', v.displayName),
                          () => window.ociServices.network.deleteVcn({ tenantId, vcnId: v.id }),
                          tr('net.deleteVcnOk')
                        )}>{tr('net.deleteBtn')}</Button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          ) : (
            <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
              <thead>
                <tr style={{ background: 'var(--bg-2)', color: 'var(--fg-3)', borderBottom: '1px solid var(--border)' }}>
                  <th style={{ textAlign: 'left', padding: '9px 14px' }}>{tr('net.colPublicIp')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px' }}>{tr('net.colName')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px' }}>{tr('net.colBindStatus')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px', width: 150 }}>{tr('net.colCreated')}</th>
                  <th style={{ textAlign: 'right', padding: '9px 14px', width: 200 }}>{tr('net.colActions')}</th>
                </tr>
              </thead>
              <tbody>
                {publicIps.length === 0 ? (
                  <tr><td colSpan={5} style={{ padding: 36, textAlign: 'center', color: 'var(--fg-3)' }}>{loading ? tr('net.loading') : tr('net.emptyPublicIps')}</td></tr>
                ) : publicIps.map(ip => (
                  <tr key={ip.id} style={{ borderBottom: '1px solid var(--border)' }}>
                    <td style={{ padding: '10px 14px' }}>
                      <span className="mono" style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{ip.ipAddress}</span>
                      <button type="button" onClick={() => copyText(ip.ipAddress, tr('net.copiedIp'))} style={{
                        marginLeft: 6, border: 'none', background: 'transparent', color: 'var(--accent)', cursor: 'pointer', fontSize: 11, fontFamily: 'inherit',
                      }}>{tr('net.copyBtn')}</button>
                    </td>
                    <td style={{ padding: '10px 14px', color: 'var(--fg-1)' }}>{ip.displayName || '—'}</td>
                    <td style={{ padding: '10px 14px' }}>
                      <span style={{
                        fontSize: 10.5, padding: '2px 7px', borderRadius: 999, fontWeight: 600,
                        background: ip.assignedEntityId ? 'var(--success-soft)' : 'var(--bg-3)',
                        color: ip.assignedEntityId ? 'var(--success)' : 'var(--fg-2)',
                      }}>
                        {ip.assignedEntityId ? tr('net.boundTag', ip.assignedEntityType || 'PRIVATE_IP') : tr('net.unboundTag')}
                      </span>
                    </td>
                    <td className="num" style={{ padding: '10px 14px', fontSize: 11.5, color: 'var(--fg-2)' }}>{ip.timeCreated || '—'}</td>
                    <td style={{ padding: '10px 14px', textAlign: 'right' }}>
                      <div style={{ display: 'inline-flex', gap: 6 }}>
                        <Button size="xs" variant="outline" disabled={!canManage} onClick={() => openEditPublicIpModal(ip)}>{tr('net.bindRenameBtn')}</Button>
                        <Button size="xs" variant="danger" disabled={!canManage} onClick={() => confirmAndRun(
                          tr('net.releaseIpTitle'), tr('net.releaseIpConfirm', ip.ipAddress),
                          () => window.ociServices.network.deletePublicIp({ tenantId, publicIpId: ip.id }),
                          tr('net.releaseIpOk')
                        )}>{tr('net.releaseBtn')}</Button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      </div>
    </div>
  );
}
