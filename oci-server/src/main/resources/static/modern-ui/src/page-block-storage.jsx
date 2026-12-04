// OCI 块存储与快照管理页面（独立数据盘 / 引导卷 / 引导卷快照 / 数据盘备份）
// 严格使用语义化 CSS 变量，适配 Claude 浅色 / Claude 深色 / 经典浅色 / 经典深色 四套外观，完整接入 i18n。

function BlockStoragePage() {
  const { t: tr } = useT();
  const shell = useShell();

  const [tenants, setTenants] = React.useState([]);
  const [tenantId, setTenantId] = React.useState(() => {
    try { return String(window.ociRouter?.read?.()?.query?.tenantId || ''); } catch (_) { return ''; }
  });
  const [loading, setLoading] = React.useState(false);
  const [errorMsg, setErrorMsg] = React.useState('');
  const [overview, setOverview] = React.useState(null);
  const [activeTab, setActiveTab] = React.useState('blockVolumes'); // blockVolumes | bootVolumes | bootBackups | volumeBackups
  const [search, setSearch] = React.useState('');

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
    if (json && json.success === false) {
      throw new Error(json.message || json.msg || fallback);
    }
    return json && 'data' in json ? json.data : json;
  };

  const loadOverview = React.useCallback(async (refresh = false) => {
    if (!tenantId) {
      setOverview(null);
      setErrorMsg('');
      return;
    }
    const seq = ++reqSeqRef.current;
    setLoading(true);
    setErrorMsg('');
    try {
      const json = await window.ociServices.blockStorage.overview({ tenantId, refresh: refresh ? true : undefined });
      if (seq !== reqSeqRef.current) return;
      setOverview(unwrap(json, tr('bs.loadFail')));
    } catch (e) {
      if (seq !== reqSeqRef.current) return;
      setOverview(null);
      setErrorMsg(e.message || tr('bs.loadFail'));
    } finally {
      if (seq === reqSeqRef.current) setLoading(false);
    }
  }, [tenantId, tr]);

  React.useEffect(() => { loadOverview(); }, [loadOverview]);

  const summary = (overview && overview.summary) || {
    blockVolumeCount: 0, attachedBlockVolumeCount: 0, blockVolumeTotalGb: 0,
    bootVolumeCount: 0, unattachedBootVolumeCount: 0, bootVolumeTotalGb: 0,
    totalStorageGb: 0, freeStorageLimitGb: 200,
    bootBackupCount: 0, volumeBackupCount: 0, totalBackupCount: 0,
    freeBackupLimit: 5, totalBackupUniqueGb: 0,
  };
  const canManage = overview ? overview.canManage !== false : false;
  const canDeleteBoot = overview ? overview.canDeleteBootVolume !== false : false;
  const ads = (overview && overview.availabilityDomains) || [];
  const subscribedRegions = (overview && overview.subscribedRegions) || [];
  const instances = (overview && overview.instances) || [];
  const blockVolumes = (overview && overview.blockVolumes) || [];
  const bootVolumes = (overview && overview.bootVolumes) || [];
  const bootBackups = (overview && overview.bootVolumeBackups) || [];
  const volumeBackups = (overview && overview.volumeBackups) || [];

  const kw = search.trim().toLowerCase();
  const matchKw = (item) => {
    if (!kw) return true;
    return [item.displayName, item.id, item.availabilityDomain, item.attachedInstanceName, item.bootVolumeName, item.volumeName]
      .filter(Boolean)
      .some(v => String(v).toLowerCase().includes(kw));
  };

  const filteredBlockVolumes = blockVolumes.filter(matchKw);
  const filteredBootVolumes = bootVolumes.filter(matchKw);
  const filteredBootBackups = bootBackups.filter(matchKw);
  const filteredVolumeBackups = volumeBackups.filter(matchKw);

  const storagePct = Math.min(100, Math.round((Number(summary.totalStorageGb || 0) / Math.max(Number(summary.freeStorageLimitGb || 200), 1)) * 100));
  const backupPct = Math.min(100, Math.round((Number(summary.totalBackupCount || 0) / Math.max(Number(summary.freeBackupLimit || 5), 1)) * 100));
  const barColorFor = (pct) => (pct >= 100 ? 'var(--danger)' : pct >= 80 ? 'var(--orange)' : 'var(--success)');

  const formatVpus = (vpus) => {
    const n = vpus == null ? 10 : Number(vpus);
    if (n === 0) return `0 VPUs (${tr('bs.vpuTierLow')})`;
    if (n === 10) return `10 VPUs (${tr('bs.vpuTierBalanced')})`;
    if (n === 20) return `20 VPUs (${tr('bs.vpuTierHigh')})`;
    return `${n} VPUs (${tr('bs.vpuTierUltra')})`;
  };

  const stateBadgeStyle = (st) => {
    const s = String(st || '').toUpperCase();
    if (s === 'AVAILABLE' || s === 'ATTACHED') return { bg: 'var(--success-soft)', fg: 'var(--success)' };
    if (s === 'PROVISIONING' || s === 'CREATING' || s === 'ATTACHING' || s === 'RESTORING') return { bg: 'var(--info-soft)', fg: 'var(--info)' };
    if (s === 'TERMINATING' || s === 'FAULTY') return { bg: 'var(--danger-soft)', fg: 'var(--danger)' };
    return { bg: 'var(--bg-3)', fg: 'var(--fg-2)' };
  };

  // 新建数据盘（支持从数据盘备份恢复）
  const openCreateVolumeModal = (fromBackup = null) => {
    if (!tenantId || !overview) return;
    const form = {
      displayName: fromBackup ? `${fromBackup.displayName || 'vol'}-restored` : '',
      availabilityDomain: ads[0] || '',
      sizeInGBs: fromBackup ? Math.max(50, Number(fromBackup.sizeInGBs || 50)) : 50,
      vpusPerGB: 10,
      volumeBackupId: fromBackup ? fromBackup.id : '',
      submitting: false,
    };
    const render = () => shell.openModal({
      title: fromBackup ? tr('bs.restoreVolTitle') : tr('bs.createVolTitle'),
      subtitle: fromBackup ? tr('bs.restoreVolSub', fromBackup.displayName || fromBackup.id) : tr('bs.createVolSub'),
      icon: 'hard-drive',
      iconColor: 'var(--accent)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
          <FormRow label={tr('bs.adLabel')} required>
            <CustomDropdown
              value={form.availabilityDomain}
              onChange={v => { form.availabilityDomain = v; render(); }}
              height={34}
              width="100%"
            >
              {ads.length === 0 && <option value="">{tr('bs.noAd')}</option>}
              {ads.map(ad => <option key={ad} value={ad}>{ad}</option>)}
            </CustomDropdown>
          </FormRow>
          <FormRow label={tr('bs.volNameLabel')} hint={tr('bs.volNameHint')}>
            <TextInput value={form.displayName} onChange={v => { form.displayName = v; render(); }} placeholder="data-disk-1" />
          </FormRow>
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
            <FormRow label={tr('bs.sizeGbLabel')} required hint={tr('bs.sizeGbHint')}>
              <TextInput
                type="number"
                value={String(form.sizeInGBs)}
                onChange={v => { form.sizeInGBs = Number(v) || 50; render(); }}
              />
            </FormRow>
            <FormRow label={tr('bs.vpusLabel')}>
              <CustomDropdown
                value={String(form.vpusPerGB)}
                onChange={v => { form.vpusPerGB = Number(v); render(); }}
                height={34}
                width="100%"
              >
                <option value="0">{tr('bs.vpu0')}</option>
                <option value="10">{tr('bs.vpu10')}</option>
                <option value="20">{tr('bs.vpu20')}</option>
                <option value="30">{tr('bs.vpu30')}</option>
              </CustomDropdown>
            </FormRow>
          </div>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button
            variant="primary"
            loading={form.submitting}
            onClick={async () => {
              if (!form.availabilityDomain) {
                shell.showToast(tr('bs.selectAdWarn'), { kind: 'warning' });
                return;
              }
              form.submitting = true;
              render();
              try {
                const json = await window.ociServices.blockStorage.createVolume({
                  tenantId,
                  compartmentId: overview.rootCompartmentId || undefined,
                  availabilityDomain: form.availabilityDomain,
                  displayName: form.displayName.trim() || undefined,
                  sizeInGBs: Number(form.sizeInGBs),
                  vpusPerGB: Number(form.vpusPerGB),
                  volumeBackupId: form.volumeBackupId || undefined,
                });
                unwrap(json, tr('bs.createVolFail'));
                shell.closeModal();
                shell.showToast(tr('bs.createVolOk'), { kind: 'success' });
                loadOverview();
              } catch (e) {
                form.submitting = false;
                render();
                shell.showToast(e.message || tr('bs.createVolFail'), { kind: 'error' });
              }
            }}
          >
            {tr('bs.confirmCreate')}
          </Button>
        </div>
      ),
    });
    render();
  };

  // 编辑容量 / VPUs（独立数据盘或引导卷共用）
  const openEditVolumeModal = (vol, isBoot) => {
    const form = {
      displayName: vol.displayName || '',
      sizeInGBs: Number(vol.sizeInGBs || 50),
      vpusPerGB: Number(vol.vpusPerGB != null ? vol.vpusPerGB : 10),
      submitting: false,
    };
    const render = () => shell.openModal({
      title: isBoot ? tr('bs.editBootTitle') : tr('bs.editVolTitle'),
      subtitle: tr('bs.editSub', vol.displayName || vol.id, vol.sizeInGBs, formatVpus(vol.vpusPerGB)),
      icon: 'sliders',
      iconColor: 'var(--info)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
          <FormRow label={tr('bs.displayName')}>
            <TextInput value={form.displayName} onChange={v => { form.displayName = v; render(); }} />
          </FormRow>
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
            <FormRow label={tr('bs.targetSizeGb')} hint={tr('bs.expandOnlyHint', vol.sizeInGBs)}>
              <TextInput
                type="number"
                value={String(form.sizeInGBs)}
                onChange={v => { form.sizeInGBs = Number(v) || Number(vol.sizeInGBs || 50); render(); }}
              />
            </FormRow>
            <FormRow label={tr('bs.vpusLabel')}>
              <CustomDropdown
                value={String(form.vpusPerGB)}
                onChange={v => { form.vpusPerGB = Number(v); render(); }}
                height={34}
                width="100%"
              >
                {[0, 10, 20, 30, 40, 50, 60, 80, 100, 120].map(v => (
                  <option key={v} value={String(v)}>{v} VPUs/GB</option>
                ))}
              </CustomDropdown>
            </FormRow>
          </div>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button
            variant="primary"
            loading={form.submitting}
            onClick={async () => {
              form.submitting = true;
              render();
              try {
                const json = isBoot
                  ? await window.ociServices.blockStorage.updateBootVolume({
                      tenantId,
                      bootVolumeId: vol.id,
                      displayName: form.displayName.trim() || undefined,
                      sizeInGBs: Number(form.sizeInGBs),
                      vpusPerGB: Number(form.vpusPerGB),
                    })
                  : await window.ociServices.blockStorage.updateVolume({
                      tenantId,
                      volumeId: vol.id,
                      displayName: form.displayName.trim() || undefined,
                      sizeInGBs: Number(form.sizeInGBs),
                      vpusPerGB: Number(form.vpusPerGB),
                    });
                unwrap(json, tr('bs.updateFail'));
                shell.closeModal();
                shell.showToast(tr('bs.updateOk'), { kind: 'success' });
                loadOverview();
              } catch (e) {
                form.submitting = false;
                render();
                shell.showToast(e.message || tr('bs.updateFail'), { kind: 'error' });
              }
            }}
          >
            {tr('bs.saveChanges')}
          </Button>
        </div>
      ),
    });
    render();
  };

  // 半虚拟化挂载数据盘
  const openAttachModal = (vol) => {
    const sameAdInstances = instances.filter(i => !vol.availabilityDomain || i.availabilityDomain === vol.availabilityDomain);
    const candidates = sameAdInstances.length > 0 ? sameAdInstances : instances;
    const form = {
      instanceId: candidates[0]?.id || '',
      isReadOnly: false,
      isShareable: false,
      submitting: false,
    };
    const render = () => shell.openModal({
      title: tr('bs.attachTitle'),
      subtitle: `${vol.displayName} · ${vol.availabilityDomain}`,
      icon: 'link',
      iconColor: 'var(--cyan)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
          <FormRow label={tr('bs.targetInstance')} required hint={tr('bs.sameAdHint')}>
            <CustomDropdown
              value={form.instanceId}
              onChange={v => { form.instanceId = v; render(); }}
              height={34}
              width="100%"
              searchable={candidates.length > 5}
            >
              {candidates.length === 0 && <option value="">{tr('bs.noAttachInstance')}</option>}
              {candidates.map(inst => (
                <option key={inst.id} value={inst.id}>
                  {inst.displayName || inst.id} ({inst.lifecycleState} · {inst.availabilityDomain})
                </option>
              ))}
            </CustomDropdown>
          </FormRow>
          <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12, color: 'var(--fg-1)', cursor: 'pointer' }}>
            <input type="checkbox" checked={form.isReadOnly} onChange={e => { form.isReadOnly = e.target.checked; render(); }} />
            <span>{tr('bs.readOnlyOpt')}</span>
          </label>
          <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 12, color: 'var(--fg-1)', cursor: 'pointer' }}>
            <input type="checkbox" checked={form.isShareable} onChange={e => { form.isShareable = e.target.checked; render(); }} />
            <span>{tr('bs.shareableOpt')}</span>
          </label>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button
            variant="primary"
            loading={form.submitting}
            disabled={!form.instanceId}
            onClick={async () => {
              form.submitting = true;
              render();
              try {
                const json = await window.ociServices.blockStorage.attachVolume({
                  tenantId,
                  volumeId: vol.id,
                  instanceId: form.instanceId,
                  isReadOnly: form.isReadOnly,
                  isShareable: form.isShareable,
                });
                unwrap(json, tr('bs.attachFail'));
                shell.closeModal();
                shell.showToast(tr('bs.attachOk'), { kind: 'success' });
                loadOverview();
              } catch (e) {
                form.submitting = false;
                render();
                shell.showToast(e.message || tr('bs.attachFail'), { kind: 'error' });
              }
            }}
          >
            {tr('bs.confirmAttach')}
          </Button>
        </div>
      ),
    });
    render();
  };

  // 创建快照 / 备份
  const openCreateBackupModal = (vol, isBoot) => {
    const form = {
      displayName: `${vol.displayName || (isBoot ? 'boot' : 'vol')}-snap`,
      type: 'INCREMENTAL',
      submitting: false,
    };
    const render = () => shell.openModal({
      title: isBoot ? tr('bs.createBootBackupTitle') : tr('bs.createVolBackupTitle'),
      subtitle: `${vol.displayName || vol.id} (${vol.sizeInGBs} GB)`,
      icon: 'camera',
      iconColor: 'var(--violet)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
          <FormRow label={tr('bs.backupName')}>
            <TextInput value={form.displayName} onChange={v => { form.displayName = v; render(); }} />
          </FormRow>
          <FormRow label={tr('bs.backupType')}>
            <div style={{ display: 'flex', gap: 8 }}>
              {[
                { v: 'INCREMENTAL', label: tr('bs.incLabel'), desc: tr('bs.incDesc') },
                { v: 'FULL', label: tr('bs.fullLabel'), desc: tr('bs.fullDesc') },
              ].map(opt => {
                const active = form.type === opt.v;
                return (
                  <button
                    key={opt.v}
                    type="button"
                    onClick={() => { form.type = opt.v; render(); }}
                    style={{
                      flex: 1, textAlign: 'left', padding: '8px 10px', borderRadius: 6, cursor: 'pointer', fontFamily: 'inherit',
                      background: active ? 'var(--accent-soft)' : 'var(--bg-2)',
                      border: `1px solid ${active ? 'var(--accent)' : 'var(--border)'}`,
                      color: active ? 'var(--accent)' : 'var(--fg-1)',
                    }}
                  >
                    <div style={{ fontSize: 12, fontWeight: 600 }}>{opt.label}</div>
                    <div style={{ fontSize: 10.5, color: 'var(--fg-3)', marginTop: 2 }}>{opt.desc}</div>
                  </button>
                );
              })}
            </div>
          </FormRow>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button
            variant="primary"
            loading={form.submitting}
            onClick={async () => {
              form.submitting = true;
              render();
              try {
                const json = isBoot
                  ? await window.ociServices.blockStorage.createBootBackup({
                      tenantId, bootVolumeId: vol.id, displayName: form.displayName.trim() || undefined, type: form.type,
                    })
                  : await window.ociServices.blockStorage.createVolumeBackup({
                      tenantId, volumeId: vol.id, displayName: form.displayName.trim() || undefined, type: form.type,
                    });
                unwrap(json, tr('bs.createBackupFail'));
                shell.closeModal();
                shell.showToast(tr('bs.createBackupOk'), { kind: 'success' });
                loadOverview();
              } catch (e) {
                form.submitting = false;
                render();
                shell.showToast(e.message || tr('bs.createBackupFail'), { kind: 'error' });
              }
            }}
          >
            {tr('bs.createBackupBtn')}
          </Button>
        </div>
      ),
    });
    render();
  };

  // 跨区复制快照
  const openCopyBackupModal = (backup, isBoot) => {
    const otherRegions = subscribedRegions.filter(r => r.regionName !== overview?.region);
    const candidates = otherRegions.length > 0 ? otherRegions : subscribedRegions;
    const form = {
      destinationRegion: candidates[0]?.regionName || '',
      displayName: `${backup.displayName || 'backup'}-copy`,
      submitting: false,
    };
    const render = () => shell.openModal({
      title: tr('bs.copyBackupTitle'),
      subtitle: tr('bs.copyBackupSub', backup.displayName || backup.id, overview?.region || '-'),
      icon: 'globe',
      iconColor: 'var(--info)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
          <FormRow label={tr('bs.destRegion')} required>
            <CustomDropdown
              value={form.destinationRegion}
              onChange={v => { form.destinationRegion = v; render(); }}
              height={34}
              width="100%"
              searchable={candidates.length > 5}
            >
              {candidates.length === 0 && <option value="">{tr('bs.singleRegionOnly')}</option>}
              {candidates.map(r => (
                <option key={r.regionName} value={r.regionName}>
                  {r.regionLabel || r.regionName} ({r.regionName})
                </option>
              ))}
            </CustomDropdown>
          </FormRow>
          <FormRow label={tr('bs.copyName')}>
            <TextInput value={form.displayName} onChange={v => { form.displayName = v; render(); }} />
          </FormRow>
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.cancel')}</Button>
          <Button
            variant="primary"
            loading={form.submitting}
            disabled={!form.destinationRegion}
            onClick={async () => {
              form.submitting = true;
              render();
              try {
                const json = isBoot
                  ? await window.ociServices.blockStorage.copyBootBackup({
                      tenantId, backupId: backup.id, destinationRegion: form.destinationRegion, displayName: form.displayName.trim() || undefined,
                    })
                  : await window.ociServices.blockStorage.copyVolumeBackup({
                      tenantId, backupId: backup.id, destinationRegion: form.destinationRegion, displayName: form.displayName.trim() || undefined,
                    });
                unwrap(json, tr('bs.copyFail'));
                shell.closeModal();
                shell.showToast(tr('bs.copyOk', form.destinationRegion), { kind: 'success' });
                loadOverview();
              } catch (e) {
                form.submitting = false;
                render();
                shell.showToast(e.message || tr('bs.copyFail'), { kind: 'error' });
              }
            }}
          >
            {tr('bs.startCopy')}
          </Button>
        </div>
      ),
    });
    render();
  };

  const confirmAndRun = async (title, message, action, okMsg) => {
    const ok = await shell.confirm({ title, message, confirmLabel: tr('bs.confirm'), danger: true });
    if (!ok) return;
    try {
      const json = await action();
      unwrap(json, tr('bs.opFail'));
      shell.showToast(okMsg, { kind: 'success' });
      loadOverview();
    } catch (e) {
      shell.showToast(e.message || tr('bs.opFail'), { kind: 'error' });
    }
  };

  const tabs = [
    { id: 'blockVolumes', label: tr('bs.tabBlockVolumes', blockVolumes.length) },
    { id: 'bootVolumes', label: tr('bs.tabBootVolumes', bootVolumes.length) },
    { id: 'bootBackups', label: tr('bs.tabBootBackups', bootBackups.length) },
    { id: 'volumeBackups', label: tr('bs.tabVolumeBackups', volumeBackups.length) },
  ];

  return (
    <div style={{ display: 'flex', flexDirection: 'column', flex: 1, minHeight: 0, gap: 12 }}>
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 10 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <div style={{
            width: 34, height: 34, borderRadius: 9,
            background: 'var(--accent-soft)', color: 'var(--accent)',
            display: 'flex', alignItems: 'center', justifyContent: 'center',
          }}>
            <Icon name="hard-drive" size={18} />
          </div>
          <div>
            <h1 style={{ margin: 0, fontSize: 'var(--page-title-size)', fontWeight: 'var(--page-title-weight)', color: 'var(--fg-0)' }}>
              {tr('bs.title')}
            </h1>
            <div style={{ fontSize: 12, color: 'var(--fg-2)' }}>
              {tr('bs.subtitle')}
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
            <option value="">{tr('bs.selectTenant')}</option>
            {tenants.map(t => (
              <option key={t.id} value={t.id}>
                {(t.tenancyName || t.name || t.userName || `#${t.id}`)} ({t.region || '-'})
              </option>
            ))}
          </CustomDropdown>
          <Button variant="primary" size="sm" icon="plus" disabled={!overview || !canManage} onClick={() => openCreateVolumeModal(null)}>
            {tr('bs.createVolBtn')}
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

      {/* 4 项 Always Free KPI 卡片 */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, minmax(0, 1fr))', gap: 12 }}>
        <div style={{ padding: '12px 14px', borderRadius: 'var(--radius)', background: 'var(--bg-1)', border: '1px solid var(--border)' }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 11, color: 'var(--fg-2)' }}>
            <span>{tr('bs.kpiTotalStorage')}</span>
            <span className="num" style={{ color: barColorFor(storagePct), fontWeight: 600 }}>{storagePct}%</span>
          </div>
          <div className="num" style={{ fontSize: 19, fontWeight: 700, color: 'var(--fg-0)', marginTop: 4 }}>
            {summary.totalStorageGb} GB
            <span style={{ fontSize: 11, fontWeight: 500, color: 'var(--fg-3)', marginLeft: 4 }}>/ {summary.freeStorageLimitGb} GB</span>
          </div>
          <div style={{ height: 5, borderRadius: 999, background: 'var(--bg-3)', marginTop: 6, overflow: 'hidden' }}>
            <div style={{ height: '100%', width: `${storagePct}%`, background: barColorFor(storagePct), borderRadius: 999 }} />
          </div>
        </div>

        <div style={{ padding: '12px 14px', borderRadius: 'var(--radius)', background: 'var(--bg-1)', border: '1px solid var(--border)' }}>
          <div style={{ fontSize: 11, color: 'var(--fg-2)' }}>{tr('bs.kpiBlockVol')}</div>
          <div className="num" style={{ fontSize: 19, fontWeight: 700, color: 'var(--cyan)', marginTop: 4 }}>
            {tr('bs.volCountUnit', summary.blockVolumeCount)}
          </div>
          <div style={{ fontSize: 11, color: 'var(--fg-3)', marginTop: 4 }}>
            {tr('bs.kpiBlockSub', summary.attachedBlockVolumeCount, summary.blockVolumeTotalGb)}
          </div>
        </div>

        <div style={{ padding: '12px 14px', borderRadius: 'var(--radius)', background: 'var(--bg-1)', border: '1px solid var(--border)' }}>
          <div style={{ fontSize: 11, color: 'var(--fg-2)' }}>{tr('bs.kpiBootVol')}</div>
          <div className="num" style={{ fontSize: 19, fontWeight: 700, color: 'var(--info)', marginTop: 4 }}>
            {tr('bs.volCountUnit', summary.bootVolumeCount)}
          </div>
          <div style={{ fontSize: 11, color: 'var(--fg-3)', marginTop: 4 }}>
            {tr('bs.kpiBootSub', summary.unattachedBootVolumeCount, summary.bootVolumeTotalGb)}
          </div>
        </div>

        <div style={{ padding: '12px 14px', borderRadius: 'var(--radius)', background: 'var(--bg-1)', border: '1px solid var(--border)' }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 11, color: 'var(--fg-2)' }}>
            <span>{tr('bs.kpiBackups', summary.freeBackupLimit)}</span>
            <span className="num" style={{ color: barColorFor(backupPct), fontWeight: 600 }}>{summary.totalBackupCount}/{summary.freeBackupLimit}</span>
          </div>
          <div className="num" style={{ fontSize: 19, fontWeight: 700, color: 'var(--violet)', marginTop: 4 }}>
            {summary.totalBackupUniqueGb} GB
            <span style={{ fontSize: 11, fontWeight: 500, color: 'var(--fg-3)', marginLeft: 4 }}>{tr('bs.uniqueUsage')}</span>
          </div>
          <div style={{ height: 5, borderRadius: 999, background: 'var(--bg-3)', marginTop: 6, overflow: 'hidden' }}>
            <div style={{ height: '100%', width: `${backupPct}%`, background: barColorFor(backupPct), borderRadius: 999 }} />
          </div>
        </div>
      </div>

      {/* 主表格区 */}
      <div style={{
        flex: 1, minHeight: 340, display: 'flex', flexDirection: 'column',
        background: 'var(--bg-1)', border: '1px solid var(--border)', borderRadius: 'var(--radius)', overflow: 'hidden',
      }}>
        <div style={{
          padding: '10px 14px', borderBottom: '1px solid var(--border)',
          display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 10,
        }}>
          <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
            {tabs.map(t => {
              const active = activeTab === t.id;
              return (
                <button
                  key={t.id}
                  type="button"
                  onClick={() => setActiveTab(t.id)}
                  style={{
                    padding: '6px 12px', borderRadius: 7, fontSize: 12, cursor: 'pointer', fontFamily: 'inherit',
                    fontWeight: active ? 600 : 500,
                    background: active ? 'var(--accent-soft)' : 'var(--bg-2)',
                    color: active ? 'var(--accent)' : 'var(--fg-2)',
                    border: `1px solid ${active ? 'var(--accent)' : 'var(--border)'}`,
                  }}
                >
                  {t.label}
                </button>
              );
            })}
          </div>
          <div style={{ width: 240 }}>
            <TextInput value={search} onChange={setSearch} placeholder={tr('bs.searchPh')} icon="search" />
          </div>
        </div>

        <div style={{ flex: 1, overflow: 'auto' }}>
          {activeTab === 'blockVolumes' && (
            <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
              <thead>
                <tr style={{ background: 'var(--bg-2)', color: 'var(--fg-3)', borderBottom: '1px solid var(--border)' }}>
                  <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600 }}>{tr('bs.colNameAd')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600, width: 150 }}>{tr('bs.colSizePerf')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600 }}>{tr('bs.colAttachedInst')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600, width: 100 }}>{tr('bs.colState')}</th>
                  <th style={{ textAlign: 'right', padding: '9px 14px', fontWeight: 600, width: 290 }}>{tr('bs.colActions')}</th>
                </tr>
              </thead>
              <tbody>
                {filteredBlockVolumes.length === 0 ? (
                  <tr><td colSpan={5} style={{ padding: 36, textAlign: 'center', color: 'var(--fg-3)' }}>{loading ? tr('bs.loading') : tr('bs.emptyBlock')}</td></tr>
                ) : filteredBlockVolumes.map(vol => {
                  const st = stateBadgeStyle(vol.lifecycleState);
                  return (
                    <tr key={vol.id} style={{ borderBottom: '1px solid var(--border)' }}>
                      <td style={{ padding: '10px 14px' }}>
                        <div style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{vol.displayName || '—'}</div>
                        <div className="mono" style={{ fontSize: 10.5, color: 'var(--fg-3)', marginTop: 2 }}>{vol.availabilityDomain}</div>
                      </td>
                      <td style={{ padding: '10px 14px' }}>
                        <div className="num" style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{vol.sizeInGBs} GB</div>
                        <div style={{ fontSize: 11, color: 'var(--fg-2)' }}>{formatVpus(vol.vpusPerGB)}</div>
                      </td>
                      <td style={{ padding: '10px 14px' }}>
                        {vol.attached ? (
                          <div>
                            <div style={{ fontWeight: 500, color: 'var(--fg-0)' }}>{vol.attachedInstanceName}</div>
                            <div className="mono" style={{ fontSize: 10.5, color: 'var(--fg-3)' }}>
                              {vol.device || 'Paravirtualized'}{vol.isReadOnly ? ' · RO' : ''}
                            </div>
                          </div>
                        ) : <span style={{ color: 'var(--fg-3)' }}>{tr('bs.unattached')}</span>}
                      </td>
                      <td style={{ padding: '10px 14px' }}>
                        <span style={{ fontSize: 10.5, padding: '2px 7px', borderRadius: 999, background: st.bg, color: st.fg, fontWeight: 600 }}>
                          {vol.lifecycleState}
                        </span>
                      </td>
                      <td style={{ padding: '10px 14px', textAlign: 'right' }}>
                        <div style={{ display: 'inline-flex', gap: 6, flexWrap: 'wrap', justifyContent: 'flex-end' }}>
                          {vol.attached ? (
                            <Button size="xs" variant="outline" disabled={!canManage} onClick={() => confirmAndRun(
                              tr('bs.detachTitle'), tr('bs.detachConfirm', vol.displayName, vol.attachedInstanceName),
                              () => window.ociServices.blockStorage.detachVolume({ tenantId, attachmentId: vol.attachmentId }),
                              tr('bs.detachOk')
                            )}>{tr('bs.detachBtn')}</Button>
                          ) : (
                            <Button size="xs" variant="outline" disabled={!canManage} onClick={() => openAttachModal(vol)}>{tr('bs.attachBtn')}</Button>
                          )}
                          <Button size="xs" variant="outline" disabled={!canManage} onClick={() => openEditVolumeModal(vol, false)}>{tr('bs.tuneBtn')}</Button>
                          <Button size="xs" variant="outline" disabled={!canManage} onClick={() => openCreateBackupModal(vol, false)}>{tr('bs.backupBtn')}</Button>
                          <Button size="xs" variant="danger" disabled={!canManage || vol.attached} onClick={() => confirmAndRun(
                            tr('bs.deleteVolTitle'), tr('bs.deleteVolConfirm', vol.displayName),
                            () => window.ociServices.blockStorage.deleteVolume({ tenantId, volumeId: vol.id }),
                            tr('bs.deleteVolOk')
                          )}>{tr('bs.deleteBtn')}</Button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}

          {activeTab === 'bootVolumes' && (
            <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
              <thead>
                <tr style={{ background: 'var(--bg-2)', color: 'var(--fg-3)', borderBottom: '1px solid var(--border)' }}>
                  <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600 }}>{tr('bs.colBootNameAd')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600, width: 150 }}>{tr('bs.colSizePerf')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600 }}>{tr('bs.colBoundInst')}</th>
                  <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600, width: 100 }}>{tr('bs.colState')}</th>
                  <th style={{ textAlign: 'right', padding: '9px 14px', fontWeight: 600, width: 240 }}>{tr('bs.colActions')}</th>
                </tr>
              </thead>
              <tbody>
                {filteredBootVolumes.length === 0 ? (
                  <tr><td colSpan={5} style={{ padding: 36, textAlign: 'center', color: 'var(--fg-3)' }}>{loading ? tr('bs.loading') : tr('bs.emptyBoot')}</td></tr>
                ) : filteredBootVolumes.map(bv => {
                  const st = stateBadgeStyle(bv.lifecycleState);
                  return (
                    <tr key={bv.id} style={{ borderBottom: '1px solid var(--border)' }}>
                      <td style={{ padding: '10px 14px' }}>
                        <div style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{bv.displayName || '—'}</div>
                        <div className="mono" style={{ fontSize: 10.5, color: 'var(--fg-3)', marginTop: 2 }}>{bv.availabilityDomain}</div>
                      </td>
                      <td style={{ padding: '10px 14px' }}>
                        <div className="num" style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{bv.sizeInGBs} GB</div>
                        <div style={{ fontSize: 11, color: 'var(--fg-2)' }}>{formatVpus(bv.vpusPerGB)}</div>
                      </td>
                      <td style={{ padding: '10px 14px' }}>
                        {bv.attached ? (
                          <span style={{ fontWeight: 500, color: 'var(--fg-0)' }}>{bv.attachedInstanceName}</span>
                        ) : (
                          <span style={{ fontSize: 11, padding: '2px 7px', borderRadius: 999, background: 'var(--orange-soft)', color: 'var(--orange)', fontWeight: 600 }}>
                            {tr('bs.orphanBoot')}
                          </span>
                        )}
                      </td>
                      <td style={{ padding: '10px 14px' }}>
                        <span style={{ fontSize: 10.5, padding: '2px 7px', borderRadius: 999, background: st.bg, color: st.fg, fontWeight: 600 }}>
                          {bv.lifecycleState}
                        </span>
                      </td>
                      <td style={{ padding: '10px 14px', textAlign: 'right' }}>
                        <div style={{ display: 'inline-flex', gap: 6 }}>
                          <Button size="xs" variant="outline" disabled={!canManage} onClick={() => openEditVolumeModal(bv, true)}>{tr('bs.tuneBtn')}</Button>
                          <Button size="xs" variant="outline" disabled={!canManage} onClick={() => openCreateBackupModal(bv, true)}>{tr('bs.createBackupBtn')}</Button>
                          <Button size="xs" variant="danger" disabled={!canDeleteBoot || bv.attached} onClick={() => confirmAndRun(
                            tr('bs.deleteBootTitle'), tr('bs.deleteBootConfirm', bv.displayName),
                            () => window.ociServices.blockStorage.deleteBootVolume({ tenantId, bootVolumeId: bv.id }),
                            tr('bs.deleteBootOk')
                          )}>{tr('bs.deleteBtn')}</Button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}

          {(activeTab === 'bootBackups' || activeTab === 'volumeBackups') && (() => {
            const isBoot = activeTab === 'bootBackups';
            const rows = isBoot ? filteredBootBackups : filteredVolumeBackups;
            return (
              <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
                <thead>
                  <tr style={{ background: 'var(--bg-2)', color: 'var(--fg-3)', borderBottom: '1px solid var(--border)' }}>
                    <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600 }}>{tr('bs.colBackupName')}</th>
                    <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600 }}>{tr('bs.colSourceVol')}</th>
                    <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600, width: 110 }}>{tr('bs.colMode')}</th>
                    <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600, width: 140 }}>{tr('bs.colTotalUnique')}</th>
                    <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600, width: 155 }}>{tr('bs.colCreated')}</th>
                    <th style={{ textAlign: 'right', padding: '9px 14px', fontWeight: 600, width: 240 }}>{tr('bs.colActions')}</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.length === 0 ? (
                    <tr><td colSpan={6} style={{ padding: 36, textAlign: 'center', color: 'var(--fg-3)' }}>{loading ? tr('bs.loading') : tr('bs.emptyBackups')}</td></tr>
                  ) : rows.map(b => (
                    <tr key={b.id} style={{ borderBottom: '1px solid var(--border)' }}>
                      <td style={{ padding: '10px 14px', fontWeight: 600, color: 'var(--fg-0)' }}>{b.displayName || '—'}</td>
                      <td style={{ padding: '10px 14px', color: 'var(--fg-2)' }}>{(isBoot ? b.bootVolumeName : b.volumeName) || '—'}</td>
                      <td style={{ padding: '10px 14px' }}>
                        <span style={{
                          fontSize: 10.5, padding: '2px 7px', borderRadius: 999, fontWeight: 600,
                          background: String(b.type).toUpperCase() === 'FULL' ? 'var(--violet-soft)' : 'var(--info-soft)',
                          color: String(b.type).toUpperCase() === 'FULL' ? 'var(--violet)' : 'var(--info)',
                        }}>
                          {b.type || 'INCREMENTAL'}
                        </span>
                      </td>
                      <td className="num" style={{ padding: '10px 14px', color: 'var(--fg-1)' }}>
                        {b.sizeInGBs} GB / <span style={{ color: 'var(--accent)', fontWeight: 600 }}>{b.uniqueSizeInGBs} GB</span>
                      </td>
                      <td className="num" style={{ padding: '10px 14px', fontSize: 11.5, color: 'var(--fg-2)' }}>{b.timeCreated || '—'}</td>
                      <td style={{ padding: '10px 14px', textAlign: 'right' }}>
                        <div style={{ display: 'inline-flex', gap: 6 }}>
                          {!isBoot && (
                            <Button size="xs" variant="outline" disabled={!canManage} onClick={() => openCreateVolumeModal(b)}>
                              {tr('bs.restoreBtn')}
                            </Button>
                          )}
                          <Button size="xs" variant="outline" disabled={!canManage} onClick={() => openCopyBackupModal(b, isBoot)}>
                            {tr('bs.copyRegionBtn')}
                          </Button>
                          <Button size="xs" variant="danger" disabled={!canManage} onClick={() => confirmAndRun(
                            tr('bs.deleteBackupTitle'), tr('bs.deleteBackupConfirm', b.displayName),
                            () => isBoot
                              ? window.ociServices.blockStorage.deleteBootBackup({ tenantId, backupId: b.id })
                              : window.ociServices.blockStorage.deleteVolumeBackup({ tenantId, backupId: b.id }),
                            tr('bs.deleteBackupOk')
                          )}>{tr('bs.deleteBtn')}</Button>
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            );
          })()}
        </div>
      </div>
    </div>
  );
}
