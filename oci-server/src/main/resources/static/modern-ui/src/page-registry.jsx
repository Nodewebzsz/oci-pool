// OCI 容器镜像仓库 (OCIR) 独立管理页面
// 严格遵循语义化 CSS 变量，全面适配 Claude 浅色 / Claude 深色 / 经典浅色 / 经典深色 四套外观。

function RegistryPage() {
  const { t: tr } = useT();
  const shell = useShell();

  const [tenants, setTenants] = React.useState([]);
  const [tenantId, setTenantId] = React.useState(() => {
    try {
      return String(window.ociRouter?.read?.()?.query?.tenantId || '');
    } catch (_) {
      return '';
    }
  });

  const [loading, setLoading] = React.useState(false);
  const [errorMsg, setErrorMsg] = React.useState('');
  const [overview, setOverview] = React.useState(null);
  const [repoSearch, setRepoSearch] = React.useState('');
  const [visFilter, setVisFilter] = React.useState('all'); // 'all' | 'private' | 'public'
  const [selectedRepoId, setSelectedRepoId] = React.useState('');

  const [imagesLoading, setImagesLoading] = React.useState(false);
  const [imagesError, setImagesError] = React.useState('');
  const [images, setImages] = React.useState([]);
  const [imageSearch, setImageSearch] = React.useState('');
  const [configSaving, setConfigSaving] = React.useState(false);

  const overviewSeqRef = React.useRef(0);
  const imagesSeqRef = React.useRef(0);

  // 加载 OCI 租户下拉选项
  React.useEffect(() => {
    let alive = true;
    window.ociServices.tenant.listParentTenants()
      .then(rows => {
        if (!alive) return;
        const normalized = (Array.isArray(rows) ? rows : [])
          .filter(t => t.cloudType == null || Number(t.cloudType) === 1)
          .map(t => ({ ...t, id: String(t.id) }));
        normalized.sort((a, b) => {
          const na = a.tenancyName || a.name || a.userName || '';
          const nb = b.tenancyName || b.name || b.userName || '';
          return na.localeCompare(nb, undefined, { sensitivity: 'base' });
        });
        setTenants(normalized);
        setTenantId(prev => {
          if (prev && normalized.some(t => t.id === prev)) return prev;
          return prev || (normalized[0] ? normalized[0].id : '');
        });
      })
      .catch(() => { if (alive) setTenants([]); });
    return () => { alive = false; };
  }, []);

  const formatBytes = (bytes) => {
    const n = Number(bytes);
    if (!Number.isFinite(n) || n < 0) return '—';
    if (n === 0) return '0 B';
    const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
    const idx = Math.min(4, Math.floor(Math.log(n) / Math.log(1024)));
    const val = n / Math.pow(1024, idx);
    return `${val.toFixed(idx === 0 ? 0 : 1)} ${units[idx]}`;
  };

  const formatTime = (val) => {
    if (!val) return '—';
    const d = new Date(val);
    if (Number.isNaN(d.getTime())) return String(val);
    const pad = n => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
  };

  const copyText = async (text, label) => {
    if (!text) return;
    try {
      await navigator.clipboard.writeText(text);
      shell.showToast(label ? `${tr('reg.copied')}: ${label}` : tr('reg.copied'), { kind: 'success' });
    } catch (_) {
      shell.showToast(tr('reg.copyFail'), { kind: 'error' });
    }
  };

  const loadImages = React.useCallback(async (tid, repo, nsFallback, refresh = false) => {
    if (!tid || !repo) {
      setImages([]);
      setImagesError('');
      return;
    }
    const seq = ++imagesSeqRef.current;
    setImagesLoading(true);
    setImagesError('');
    try {
      const json = await window.ociServices.registry.images({
        tenantId: tid,
        repositoryId: repo.id,
        repositoryName: repo.displayName,
        namespace: repo.namespace || nsFallback || '',
        refresh: refresh ? true : undefined,
      });
      if (seq !== imagesSeqRef.current) return;
      if (json && json.success === false) {
        throw new Error(json.message || json.msg || tr('reg.loadImagesFail'));
      }
      const data = json && 'data' in json ? json.data : json;
      setImages((data && data.items) || []);
    } catch (e) {
      if (seq !== imagesSeqRef.current) return;
      setImages([]);
      setImagesError(e.message || tr('reg.loadImagesFail'));
    } finally {
      if (seq === imagesSeqRef.current) setImagesLoading(false);
    }
  }, [tr]);

  const loadOverview = React.useCallback(async (preserveSelection = true, preferredRepoId = '', refresh = false) => {
    if (!tenantId) {
      setOverview(null);
      setSelectedRepoId('');
      setImages([]);
      setErrorMsg('');
      return;
    }
    const seq = ++overviewSeqRef.current;
    setLoading(true);
    setErrorMsg('');
    try {
      const json = await window.ociServices.registry.overview({ tenantId, refresh: refresh ? true : undefined });
      if (seq !== overviewSeqRef.current) return;
      if (json && json.success === false) {
        throw new Error(json.message || json.msg || tr('reg.loadFail'));
      }
      const data = json && 'data' in json ? json.data : json;
      setOverview(data || null);
      const repos = (data && data.repositories) || [];
      const targetId = preferredRepoId || (preserveSelection ? selectedRepoId : '');
      const matched = targetId ? repos.find(r => r.id === targetId) : null;
      const nextRepo = matched || repos[0] || null;
      setSelectedRepoId(nextRepo ? nextRepo.id : '');
      if (nextRepo) {
        loadImages(tenantId, nextRepo, data && data.namespace, refresh);
      } else {
        setImages([]);
      }
    } catch (e) {
      if (seq !== overviewSeqRef.current) return;
      setOverview(null);
      setSelectedRepoId('');
      setImages([]);
      setErrorMsg(e.message || tr('reg.loadFail'));
    } finally {
      if (seq === overviewSeqRef.current) setLoading(false);
    }
  }, [tenantId, selectedRepoId, loadImages, tr]);

  React.useEffect(() => {
    setSelectedRepoId('');
    setImages([]);
    setImageSearch('');
    loadOverview(false);
  }, [tenantId]);

  const repos = (overview && overview.repositories) || [];
  const selectedRepo = repos.find(r => r.id === selectedRepoId) || null;
  const summary = (overview && overview.summary) || {
    repositoryCount: 0, publicCount: 0, privateCount: 0,
    imageCount: 0, layerCount: 0, layersSizeInBytes: 0, billableSizeInGBs: 0, freeLimitGBs: 500,
  };

  const filteredRepos = React.useMemo(() => {
    const kw = repoSearch.trim().toLowerCase();
    return repos.filter(r => {
      if (visFilter === 'public' && !r.isPublic) return false;
      if (visFilter === 'private' && r.isPublic) return false;
      if (!kw) return true;
      return (r.displayName || '').toLowerCase().includes(kw) || (r.id || '').toLowerCase().includes(kw);
    });
  }, [repos, repoSearch, visFilter]);

  const filteredImages = React.useMemo(() => {
    const kw = imageSearch.trim().toLowerCase();
    return images.filter(img => {
      if (!kw) return true;
      return (img.version || '').toLowerCase().includes(kw)
        || (img.digest || '').toLowerCase().includes(kw)
        || (img.displayName || '').toLowerCase().includes(kw);
    });
  }, [images, imageSearch]);

  const freeLimitGb = summary.freeLimitGBs || 500;
  const freePercent = React.useMemo(() => {
    const bytes = Number(summary.layersSizeInBytes || 0);
    const limitBytes = freeLimitGb * 1024 * 1024 * 1024;
    if (bytes <= 0 || limitBytes <= 0) return 0;
    return Math.min(100, Math.round((bytes / limitBytes) * 1000) / 10);
  }, [summary.layersSizeInBytes, freeLimitGb]);

  const handleSelectRepo = (repo) => {
    if (!repo || repo.id === selectedRepoId) return;
    setSelectedRepoId(repo.id);
    setImageSearch('');
    loadImages(tenantId, repo, overview && overview.namespace);
  };

  const handleToggleAutoCreate = async () => {
    if (!tenantId || !overview || configSaving) return;
    const nextVal = !overview.isRepositoryCreatedOnFirstPush;
    setConfigSaving(true);
    try {
      const json = await window.ociServices.registry.updateConfig({
        tenantId,
        isRepositoryCreatedOnFirstPush: nextVal,
      });
      if (json && json.success === false) {
        throw new Error(json.message || json.msg || tr('reg.configUpdateFail'));
      }
      setOverview(prev => prev ? { ...prev, isRepositoryCreatedOnFirstPush: nextVal } : prev);
      shell.showToast(nextVal ? tr('reg.autoCreateOn') : tr('reg.autoCreateOff'), { kind: 'success' });
    } catch (e) {
      shell.showToast(e.message || tr('reg.configUpdateFail'), { kind: 'error' });
    } finally {
      setConfigSaving(false);
    }
  };

  const handleToggleRepoVisibility = async (repo) => {
    if (!tenantId || !repo) return;
    const targetPublic = !repo.isPublic;
    const confirmed = await shell.confirm({
      title: targetPublic ? tr('reg.makePublicTitle') : tr('reg.makePrivateTitle'),
      message: targetPublic
        ? tr('reg.togglePublicConfirm', repo.displayName)
        : tr('reg.togglePrivateConfirm', repo.displayName),
      confirmLabel: targetPublic ? tr('reg.makePublic') : tr('reg.makePrivate'),
      danger: targetPublic,
    });
    if (!confirmed) return;
    try {
      const json = await window.ociServices.registry.updateRepo({
        tenantId,
        repositoryId: repo.id,
        isPublic: targetPublic,
      });
      if (json && json.success === false) {
        throw new Error(json.message || json.msg || tr('reg.updateRepoFail'));
      }
      shell.showToast(tr('reg.updateRepoOk'), { kind: 'success' });
      loadOverview(true, repo.id);
    } catch (e) {
      shell.showToast(e.message || tr('reg.updateRepoFail'), { kind: 'error' });
    }
  };

  const handleDeleteRepo = async (repo) => {
    if (!tenantId || !repo) return;
    const confirmed = await shell.confirm({
      title: tr('reg.deleteRepoTitle'),
      message: tr('reg.deleteRepoConfirm', repo.displayName),
      confirmLabel: tr('common.delete'),
      danger: true,
    });
    if (!confirmed) return;
    try {
      const json = await window.ociServices.registry.deleteRepo({
        tenantId,
        repositoryId: repo.id,
      });
      if (json && json.success === false) {
        throw new Error(json.message || json.msg || tr('reg.deleteRepoFail'));
      }
      shell.showToast(tr('reg.deleteRepoOk'), { kind: 'success' });
      loadOverview(false);
    } catch (e) {
      shell.showToast(e.message || tr('reg.deleteRepoFail'), { kind: 'error' });
    }
  };

  const handleDeleteImage = async (img) => {
    if (!tenantId || !img) return;
    const confirmed = await shell.confirm({
      title: tr('reg.deleteImageTitle'),
      message: tr('reg.deleteImageConfirm', img.version || img.digest || img.id),
      confirmLabel: tr('common.delete'),
      danger: true,
    });
    if (!confirmed) return;
    try {
      const json = await window.ociServices.registry.deleteImage({
        tenantId,
        imageId: img.id,
      });
      if (json && json.success === false) {
        throw new Error(json.message || json.msg || tr('reg.deleteImageFail'));
      }
      shell.showToast(tr('reg.deleteImageOk'), { kind: 'success' });
      loadOverview(true, selectedRepoId);
    } catch (e) {
      shell.showToast(e.message || tr('reg.deleteImageFail'), { kind: 'error' });
    }
  };

  // 新建仓库弹窗
  const openCreateRepoModal = () => {
    if (!tenantId) {
      shell.showToast(tr('reg.selectTenantFirst'), { kind: 'warning' });
      return;
    }
    const form = { displayName: '', isPublic: false, isImmutable: false, readmeContent: '', submitting: false };
    const ep = (overview && overview.registryEndpoint) || '<region-key>.ocir.io';
    const ns = (overview && overview.namespace) || '<namespace>';

    const render = () => {
      const previewName = form.displayName.trim().toLowerCase() || 'app/backend';
      const previewUri = `${ep}/${ns}/${previewName}`;
      shell.openModal({
        title: tr('reg.createRepo'),
        subtitle: tr('reg.createRepoSub'),
        icon: 'box',
        iconColor: 'var(--accent)',
        size: 'md',
        body: (
          <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
            <FormRow label={tr('reg.repoName')} required hint={tr('reg.repoNameHint')}>
              <TextInput
                value={form.displayName}
                onChange={v => { form.displayName = v; render(); }}
                placeholder="app/backend"
                mono
              />
            </FormRow>
            <div style={{
              padding: '8px 12px', borderRadius: 6,
              background: 'var(--bg-2)', border: '1px solid var(--border)',
              fontSize: 11.5, color: 'var(--fg-2)',
            }}>
              <div style={{ fontSize: 10.5, color: 'var(--fg-3)', marginBottom: 3 }}>{tr('reg.previewUri')}</div>
              <div className="mono" style={{ color: 'var(--fg-0)', wordBreak: 'break-all' }}>{previewUri}</div>
            </div>
            <FormRow label={tr('reg.visibility')}>
              <div style={{ display: 'flex', gap: 8 }}>
                {[
                  { v: false, label: tr('reg.private'), desc: tr('reg.privateDesc') },
                  { v: true, label: tr('reg.public'), desc: tr('reg.publicDesc') },
                ].map(opt => {
                  const active = form.isPublic === opt.v;
                  return (
                    <button
                      key={String(opt.v)}
                      type="button"
                      onClick={() => { form.isPublic = opt.v; render(); }}
                      style={{
                        flex: 1, textAlign: 'left', padding: '8px 10px', borderRadius: 6, cursor: 'pointer',
                        background: active ? 'var(--accent-soft)' : 'var(--bg-2)',
                        border: `1px solid ${active ? 'var(--accent)' : 'var(--border)'}`,
                        color: active ? 'var(--accent)' : 'var(--fg-1)',
                        fontFamily: 'inherit',
                      }}
                    >
                      <div style={{ fontSize: 12, fontWeight: 600 }}>{opt.label}</div>
                      <div style={{ fontSize: 10.5, color: 'var(--fg-3)', marginTop: 2 }}>{opt.desc}</div>
                    </button>
                  );
                })}
              </div>
            </FormRow>
            <label style={{
              display: 'flex', alignItems: 'flex-start', gap: 8, cursor: 'pointer',
              padding: '8px 10px', borderRadius: 6,
              background: 'var(--bg-2)', border: '1px solid var(--border)',
            }}>
              <input
                type="checkbox"
                checked={form.isImmutable}
                onChange={e => { form.isImmutable = e.target.checked; render(); }}
                style={{ marginTop: 2 }}
              />
              <div>
                <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--fg-0)' }}>{tr('reg.immutable')}</div>
                <div style={{ fontSize: 11, color: 'var(--fg-3)' }}>{tr('reg.immutableDesc')}</div>
              </div>
            </label>
            <FormRow label="README (Markdown)">
              <textarea
                value={form.readmeContent}
                onChange={e => { form.readmeContent = e.target.value; render(); }}
                rows={3}
                placeholder={tr('reg.readmePlaceholder')}
                style={{
                  width: '100%', padding: '8px 10px', borderRadius: 6,
                  background: 'var(--bg-2)', border: '1px solid var(--border)',
                  color: 'var(--fg-0)', fontFamily: 'var(--font-mono)', fontSize: 12,
                  resize: 'vertical',
                }}
              />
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
                const name = form.displayName.trim().toLowerCase();
                if (!name) {
                  shell.showToast(tr('reg.repoNameRequired'), { kind: 'warning' });
                  return;
                }
                form.submitting = true;
                render();
                try {
                  const json = await window.ociServices.registry.createRepo({
                    tenantId,
                    displayName: name,
                    isPublic: form.isPublic,
                    isImmutable: form.isImmutable,
                    readmeContent: form.readmeContent.trim() || undefined,
                  });
                  if (json && json.success === false) {
                    throw new Error(json.message || json.msg || tr('reg.createRepoFail'));
                  }
                  const created = json && 'data' in json ? json.data : json;
                  shell.closeModal();
                  shell.showToast(tr('reg.createRepoOk'), { kind: 'success' });
                  loadOverview(false, created && created.id ? created.id : '');
                } catch (e) {
                  form.submitting = false;
                  render();
                  shell.showToast(e.message || tr('reg.createRepoFail'), { kind: 'error' });
                }
              }}
            >
              {tr('reg.createRepo')}
            </Button>
          </div>
        ),
      });
    };
    render();
  };

  // Docker / Podman 登录与推送指南弹窗
  const openGuideModal = () => {
    const ep = (overview && overview.registryEndpoint) || '<region-key>.ocir.io';
    const ns = (overview && overview.namespace) || '<namespace>';
    const repoPath = (selectedRepo && selectedRepo.fullPath) || `${ep}/${ns}/my-app`;
    const cmds = [
      { title: tr('reg.guideStep1'), cmd: `docker login ${ep} -u '${ns}/<iam-username>'` },
      { title: tr('reg.guideStep2'), cmd: `docker tag my-local-image:latest ${repoPath}:v1` },
      { title: tr('reg.guideStep3'), cmd: `docker push ${repoPath}:v1` },
      { title: tr('reg.guideStep4'), cmd: `docker pull ${repoPath}:v1` },
    ];
    shell.openModal({
      title: tr('reg.guideTitle'),
      subtitle: `${ep} · Namespace: ${ns}`,
      icon: 'terminal',
      iconColor: 'var(--cyan)',
      size: 'md',
      body: (
        <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 12 }}>
          <div style={{
            padding: '10px 12px', borderRadius: 6,
            background: 'var(--info-soft)', border: '1px solid var(--info)',
            fontSize: 12, color: 'var(--fg-1)', lineHeight: 1.6,
          }}>
            {tr('reg.guidePrefix')}<span className="mono" style={{ fontWeight: 600 }}>{ns}/&lt;iam-username&gt;</span>{tr('reg.guideDomainPrefix')}<span className="mono">{ns}/&lt;domain&gt;/&lt;username&gt;</span>{tr('reg.guideSuffix')}
          </div>
          {cmds.map((item, idx) => (
            <div key={idx} style={{
              padding: 12, borderRadius: 8,
              background: 'var(--bg-2)', border: '1px solid var(--border)',
            }}>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: 6 }}>
                <span style={{ fontSize: 11.5, fontWeight: 600, color: 'var(--fg-1)' }}>{item.title}</span>
                <Button size="xs" variant="outline" icon="copy" onClick={() => copyText(item.cmd)}>
                  {tr('common.copy')}
                </Button>
              </div>
              <pre className="mono" style={{
                margin: 0, padding: '8px 10px', borderRadius: 6,
                background: 'var(--surface-code)', color: 'var(--on-dark)',
                fontSize: 11.5, overflowX: 'auto', whiteSpace: 'pre-wrap', wordBreak: 'break-all',
              }}>
                {item.cmd}
              </pre>
            </div>
          ))}
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
          <Button variant="primary" onClick={() => shell.closeModal()}>{tr('common.close')}</Button>
        </div>
      ),
    });
  };

  // 镜像详情弹窗
  const openImageDetailModal = async (img) => {
    if (!tenantId || !img) return;
    shell.openModal({
      title: img.version ? `${img.repositoryName || ''}:${img.version}` : (img.displayName || tr('reg.imageDetail')),
      subtitle: img.digest || img.id,
      icon: 'layers',
      iconColor: 'var(--violet)',
      size: 'lg',
      body: (
        <div style={{ padding: 36, textAlign: 'center', color: 'var(--fg-3)', fontSize: 12 }}>
          {tr('reg.loadingDetail')}
        </div>
      ),
      footer: (
        <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
          <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.close')}</Button>
        </div>
      ),
    });
    try {
      const json = await window.ociServices.registry.imageDetail({ tenantId, imageId: img.id });
      if (json && json.success === false) {
        throw new Error(json.message || json.msg || tr('reg.loadDetailFail'));
      }
      const detail = json && 'data' in json ? json.data : json;
      const layers = (detail && detail.layers) || [];
      const versions = (detail && detail.versions) || [];
      shell.openModal({
        title: detail?.version ? `${detail.repositoryName || ''}:${detail.version}` : (detail?.displayName || tr('reg.imageDetail')),
        subtitle: detail?.digest || detail?.id || '',
        icon: 'layers',
        iconColor: 'var(--violet)',
        size: 'lg',
        body: (
          <div style={{ padding: 20, display: 'flex', flexDirection: 'column', gap: 14 }}>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 10 }}>
              {[
                { label: tr('reg.layersSize'), value: formatBytes(detail?.layersSizeInBytes), color: 'var(--cyan)' },
                { label: tr('reg.manifestSize'), value: formatBytes(detail?.manifestSizeInBytes), color: 'var(--info)' },
                { label: tr('reg.pullCount'), value: detail?.pullCount != null ? String(detail.pullCount) : '0', color: 'var(--accent)' },
                { label: tr('reg.lastPulled'), value: formatTime(detail?.timeLastPulled), color: 'var(--fg-1)' },
              ].map((m, i) => (
                <div key={i} style={{
                  padding: '10px 12px', borderRadius: 8,
                  background: 'var(--bg-2)', border: '1px solid var(--border)',
                }}>
                  <div style={{ fontSize: 11, color: 'var(--fg-3)' }}>{m.label}</div>
                  <div className="num" style={{ fontSize: 13.5, fontWeight: 600, color: m.color, marginTop: 4 }}>{m.value}</div>
                </div>
              ))}
            </div>

            {img.pullReference && (
              <div style={{
                padding: '10px 12px', borderRadius: 8,
                background: 'var(--bg-2)', border: '1px solid var(--border)',
                display: 'flex', alignItems: 'center', gap: 10,
              }}>
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div style={{ fontSize: 10.5, color: 'var(--fg-3)', marginBottom: 2 }}>{tr('reg.pullCmd')}</div>
                  <div className="mono" style={{ fontSize: 11.5, color: 'var(--fg-0)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                    docker pull {img.pullReference}
                  </div>
                </div>
                <Button size="xs" variant="outline" icon="copy" onClick={() => copyText(`docker pull ${img.pullReference}`, 'pull')}>
                  {tr('common.copy')}
                </Button>
              </div>
            )}

            {versions.length > 0 && (
              <div>
                <div style={{ fontSize: 11.5, fontWeight: 600, color: 'var(--fg-1)', marginBottom: 6 }}>
                  {tr('reg.versions')} ({versions.length})
                </div>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                  {versions.map((v, idx) => (
                    <span key={idx} className="mono" style={{
                      fontSize: 11, padding: '3px 8px', borderRadius: 999,
                      background: 'var(--accent-soft)', color: 'var(--accent)',
                      border: '1px solid var(--border)',
                    }}>
                      {v.version || 'untagged'}
                    </span>
                  ))}
                </div>
              </div>
            )}

            <div>
              <div style={{ fontSize: 11.5, fontWeight: 600, color: 'var(--fg-1)', marginBottom: 6 }}>
                {tr('reg.layers')} ({layers.length})
              </div>
              <div style={{
                border: '1px solid var(--border)', borderRadius: 8,
                overflow: 'hidden', maxHeight: 240, overflowY: 'auto',
              }}>
                <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 11.5 }}>
                  <thead>
                    <tr style={{ background: 'var(--bg-2)', color: 'var(--fg-3)' }}>
                      <th style={{ textAlign: 'left', padding: '7px 10px', fontWeight: 600 }}>Digest</th>
                      <th style={{ textAlign: 'right', padding: '7px 10px', fontWeight: 600, width: 96 }}>{tr('reg.size')}</th>
                      <th style={{ textAlign: 'right', padding: '7px 10px', fontWeight: 600, width: 140 }}>{tr('reg.createdAt')}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {layers.length === 0 ? (
                      <tr><td colSpan={3} style={{ padding: 16, textAlign: 'center', color: 'var(--fg-3)' }}>{tr('reg.noLayers')}</td></tr>
                    ) : layers.map((l, idx) => (
                      <tr key={idx} style={{ borderTop: '1px solid var(--border)' }}>
                        <td className="mono" style={{ padding: '7px 10px', color: 'var(--fg-1)', wordBreak: 'break-all' }}>{l.digest || '—'}</td>
                        <td className="num" style={{ padding: '7px 10px', textAlign: 'right', color: 'var(--fg-1)' }}>{formatBytes(l.sizeInBytes)}</td>
                        <td className="num" style={{ padding: '7px 10px', textAlign: 'right', color: 'var(--fg-2)' }}>{formatTime(l.timeCreated)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
        ),
        footer: (
          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
            <Button variant="outline" onClick={() => shell.closeModal()}>{tr('common.close')}</Button>
          </div>
        ),
      });
    } catch (e) {
      shell.closeModal();
      shell.showToast(e.message || tr('reg.loadDetailFail'), { kind: 'error' });
    }
  };

  const freeBarColor = freePercent >= 90 ? 'var(--danger)' : freePercent >= 70 ? 'var(--orange)' : 'var(--success)';

  return (
    <div style={{ display: 'flex', flexDirection: 'column', flex: 1, minHeight: 0, gap: 12 }}>
      {/* 页头 */}
      <div style={{
        display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 10,
      }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <div style={{
            width: 34, height: 34, borderRadius: 9,
            background: 'var(--accent-soft)', color: 'var(--accent)',
            display: 'flex', alignItems: 'center', justifyContent: 'center',
          }}>
            <Icon name="box" size={18} />
          </div>
          <div>
            <h1 style={{ margin: 0, fontSize: 'var(--page-title-size)', fontWeight: 'var(--page-title-weight)', color: 'var(--fg-0)' }}>
              {tr('reg.title')}
            </h1>
            <div style={{ fontSize: 12, color: 'var(--fg-2)' }}>{tr('reg.subtitle')}</div>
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
            <option value="">{tr('reg.selectTenant')}</option>
            {tenants.map(t => (
              <option key={t.id} value={t.id}>
                {(t.tenancyName || t.name || t.userName || `#${t.id}`)} ({t.region || '-'})
              </option>
            ))}
          </CustomDropdown>
          <Button variant="outline" size="sm" icon="terminal" onClick={openGuideModal} disabled={!overview}>
            {tr('reg.guideBtn')}
          </Button>
          <Button variant="primary" size="sm" icon="plus" onClick={openCreateRepoModal} disabled={!tenantId}>
            {tr('reg.createRepo')}
          </Button>
          <Button variant="outline" size="sm" icon="refresh-cw" onClick={() => loadOverview(true, '', true)} loading={loading}>
            {tr('common.refresh')}
          </Button>
        </div>
      </div>

      {/* 错误横幅 */}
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

      {/* 顶部 4 KPI 概览卡片 */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, minmax(0, 1fr))', gap: 12 }}>
        <div style={{
          padding: '12px 14px', borderRadius: 'var(--radius)',
          background: 'var(--bg-1)', border: '1px solid var(--border)',
        }}>
          <div style={{ fontSize: 11, color: 'var(--fg-2)' }}>{tr('reg.kpi.repos')}</div>
          <div className="num" style={{ fontSize: 20, fontWeight: 700, color: 'var(--fg-0)', marginTop: 4 }}>
            {summary.repositoryCount}
          </div>
          <div style={{ fontSize: 11, color: 'var(--fg-3)', marginTop: 4 }}>
            {tr('reg.public')} {summary.publicCount} · {tr('reg.private')} {summary.privateCount}
          </div>
        </div>

        <div style={{
          padding: '12px 14px', borderRadius: 'var(--radius)',
          background: 'var(--bg-1)', border: '1px solid var(--border)',
        }}>
          <div style={{ fontSize: 11, color: 'var(--fg-2)' }}>{tr('reg.kpi.images')}</div>
          <div className="num" style={{ fontSize: 20, fontWeight: 700, color: 'var(--fg-0)', marginTop: 4 }}>
            {summary.imageCount}
          </div>
          <div style={{ fontSize: 11, color: 'var(--fg-3)', marginTop: 4 }}>
            {tr('reg.kpi.layers')}: <span className="num">{summary.layerCount}</span>
          </div>
        </div>

        <div style={{
          padding: '12px 14px', borderRadius: 'var(--radius)',
          background: 'var(--bg-1)', border: '1px solid var(--border)',
        }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', fontSize: 11, color: 'var(--fg-2)' }}>
            <span>{tr('reg.kpi.storage')}</span>
            <span className="num" style={{ color: freeBarColor, fontWeight: 600 }}>{freePercent}%</span>
          </div>
          <div className="num" style={{ fontSize: 18, fontWeight: 700, color: 'var(--fg-0)', marginTop: 4 }}>
            {formatBytes(summary.layersSizeInBytes)}
            <span style={{ fontSize: 11, fontWeight: 500, color: 'var(--fg-3)', marginLeft: 4 }}>/ {freeLimitGb} GB</span>
          </div>
          <div style={{ height: 5, borderRadius: 999, background: 'var(--bg-3)', marginTop: 6, overflow: 'hidden' }}>
            <div style={{
              height: '100%', width: `${Math.max(freePercent, summary.layersSizeInBytes > 0 ? 2 : 0)}%`,
              background: freeBarColor, borderRadius: 999, transition: 'width 200ms ease',
            }} />
          </div>
        </div>

        <div style={{
          padding: '12px 14px', borderRadius: 'var(--radius)',
          background: 'var(--bg-1)', border: '1px solid var(--border)',
          display: 'flex', flexDirection: 'column', justifyContent: 'space-between', gap: 6,
        }}>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6 }}>
            <span style={{ fontSize: 11, color: 'var(--fg-2)' }}>{tr('reg.kpi.endpoint')}</span>
            {overview?.registryEndpoint && (
              <button
                type="button"
                onClick={() => copyText(overview.registryEndpoint, 'Endpoint')}
                style={{
                  border: 'none', background: 'transparent', color: 'var(--accent)',
                  cursor: 'pointer', fontSize: 11, padding: 0, fontFamily: 'inherit',
                }}
              >
                {tr('common.copy')}
              </button>
            )}
          </div>
          <div className="mono" style={{
            fontSize: 12.5, fontWeight: 600, color: 'var(--fg-0)',
            overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap',
          }}>
            {overview?.registryEndpoint || '—'}
          </div>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6, fontSize: 11, color: 'var(--fg-3)' }}>
            <span className="mono" style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
              NS: {overview?.namespace || '—'}
            </span>
            <label style={{ display: 'inline-flex', alignItems: 'center', gap: 4, cursor: overview ? 'pointer' : 'default', color: 'var(--fg-2)', flexShrink: 0 }}>
              <input
                type="checkbox"
                checked={Boolean(overview?.isRepositoryCreatedOnFirstPush)}
                disabled={!overview || configSaving}
                onChange={handleToggleAutoCreate}
              />
              <span>{tr('reg.autoCreateShort')}</span>
            </label>
          </div>
        </div>
      </div>

      {/* 主双栏工作区：左侧仓库列表 + 右侧镜像标签表 */}
      <div style={{ display: 'flex', gap: 12, flex: 1, minHeight: 360 }}>
        {/* 左栏：仓库列表 */}
        <div style={{
          width: 310, flexShrink: 0, display: 'flex', flexDirection: 'column',
          background: 'var(--bg-1)', border: '1px solid var(--border)', borderRadius: 'var(--radius)',
          overflow: 'hidden',
        }}>
          <div style={{ padding: 12, borderBottom: '1px solid var(--border)', display: 'flex', flexDirection: 'column', gap: 8 }}>
            <TextInput
              value={repoSearch}
              onChange={setRepoSearch}
              placeholder={tr('reg.searchRepo')}
              icon="search"
            />
            <div style={{ display: 'flex', gap: 6 }}>
              {[
                { id: 'all', label: tr('reg.filter.all') },
                { id: 'private', label: tr('reg.private') },
                { id: 'public', label: tr('reg.public') },
              ].map(tab => {
                const active = visFilter === tab.id;
                return (
                  <button
                    key={tab.id}
                    type="button"
                    onClick={() => setVisFilter(tab.id)}
                    style={{
                      flex: 1, padding: '4px 8px', borderRadius: 6, fontSize: 11, cursor: 'pointer',
                      fontFamily: 'inherit', fontWeight: active ? 600 : 500,
                      background: active ? 'var(--accent-soft)' : 'var(--bg-2)',
                      color: active ? 'var(--accent)' : 'var(--fg-2)',
                      border: `1px solid ${active ? 'var(--accent)' : 'var(--border)'}`,
                    }}
                  >
                    {tab.label}
                  </button>
                );
              })}
            </div>
          </div>

          <div style={{ flex: 1, overflowY: 'auto', padding: 8, display: 'flex', flexDirection: 'column', gap: 6 }}>
            {!tenantId ? (
              <div style={{ padding: 28, textAlign: 'center', color: 'var(--fg-3)', fontSize: 12 }}>
                {tr('reg.selectTenantFirst')}
              </div>
            ) : loading && repos.length === 0 ? (
              <div style={{ padding: 28, textAlign: 'center', color: 'var(--fg-3)', fontSize: 12 }}>
                {tr('reg.loading')}
              </div>
            ) : filteredRepos.length === 0 ? (
              <div style={{ padding: 28, textAlign: 'center', color: 'var(--fg-3)', fontSize: 12 }}>
                {tr('reg.noRepos')}
              </div>
            ) : filteredRepos.map(repo => {
              const active = repo.id === selectedRepoId;
              return (
                <div
                  key={repo.id}
                  onClick={() => handleSelectRepo(repo)}
                  style={{
                    padding: '10px 12px', borderRadius: 8, cursor: 'pointer',
                    background: active ? 'var(--accent-soft)' : 'var(--bg-2)',
                    border: `1px solid ${active ? 'var(--accent)' : 'var(--border)'}`,
                    transition: 'border-color 120ms ease, background 120ms ease',
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6 }}>
                    <span className="mono" style={{
                      fontSize: 12.5, fontWeight: 600,
                      color: active ? 'var(--accent)' : 'var(--fg-0)',
                      overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap',
                    }}>
                      {repo.displayName}
                    </span>
                    <span style={{
                      fontSize: 10, padding: '1px 6px', borderRadius: 999, flexShrink: 0, fontWeight: 600,
                      background: repo.isPublic ? 'var(--orange-soft)' : 'var(--info-soft)',
                      color: repo.isPublic ? 'var(--orange)' : 'var(--info)',
                    }}>
                      {repo.isPublic ? tr('reg.public') : tr('reg.private')}
                    </span>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', marginTop: 6, fontSize: 11, color: 'var(--fg-2)' }}>
                    <span className="num">{repo.imageCount || 0} {tr('reg.imagesUnit')}</span>
                    <span className="num">{formatBytes(repo.layersSizeInBytes)}</span>
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        {/* 右栏：仓库详情与镜像列表 */}
        <div style={{
          flex: 1, minWidth: 0, display: 'flex', flexDirection: 'column',
          background: 'var(--bg-1)', border: '1px solid var(--border)', borderRadius: 'var(--radius)',
          overflow: 'hidden',
        }}>
          {!selectedRepo ? (
            <div style={{
              flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center',
              gap: 8, color: 'var(--fg-3)', padding: 32,
            }}>
              <Icon name="box" size={28} style={{ opacity: 0.45 }} />
              <div style={{ fontSize: 13 }}>{tenantId ? tr('reg.selectRepoHint') : tr('reg.selectTenantFirst')}</div>
            </div>
          ) : (
            <>
              {/* 仓库操作栏 */}
              <div style={{
                padding: '12px 16px', borderBottom: '1px solid var(--border)',
                display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 10,
              }}>
                <div style={{ minWidth: 0, flex: 1 }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
                    <span className="mono" style={{ fontSize: 14, fontWeight: 700, color: 'var(--fg-0)' }}>
                      {selectedRepo.displayName}
                    </span>
                    <span style={{
                      fontSize: 10.5, padding: '2px 8px', borderRadius: 999, fontWeight: 600,
                      background: selectedRepo.isPublic ? 'var(--orange-soft)' : 'var(--info-soft)',
                      color: selectedRepo.isPublic ? 'var(--orange)' : 'var(--info)',
                    }}>
                      {selectedRepo.isPublic ? tr('reg.public') : tr('reg.private')}
                    </span>
                    {selectedRepo.isImmutable && (
                      <span style={{
                        fontSize: 10.5, padding: '2px 8px', borderRadius: 999, fontWeight: 600,
                        background: 'var(--violet-soft)', color: 'var(--violet)',
                      }}>
                        {tr('reg.immutableTag')}
                      </span>
                    )}
                  </div>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 6, marginTop: 4, fontSize: 11.5, color: 'var(--fg-2)' }}>
                    <span className="mono" style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                      {selectedRepo.fullPath}
                    </span>
                    <button
                      type="button"
                      onClick={() => copyText(selectedRepo.fullPath, 'URI')}
                      style={{
                        border: 'none', background: 'transparent', color: 'var(--accent)',
                        cursor: 'pointer', fontSize: 11, padding: '0 4px', fontFamily: 'inherit', flexShrink: 0,
                      }}
                    >
                      {tr('common.copy')}
                    </button>
                  </div>
                </div>

                <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexShrink: 0 }}>
                  <Button
                    size="xs"
                    variant="outline"
                    icon={selectedRepo.isPublic ? 'lock' : 'globe'}
                    onClick={() => handleToggleRepoVisibility(selectedRepo)}
                  >
                    {selectedRepo.isPublic ? tr('reg.makePrivate') : tr('reg.makePublic')}
                  </Button>
                  <Button
                    size="xs"
                    variant="danger"
                    icon="trash-2"
                    onClick={() => handleDeleteRepo(selectedRepo)}
                  >
                    {tr('reg.deleteRepo')}
                  </Button>
                </div>
              </div>

              {/* 镜像筛选工具栏 */}
              <div style={{
                padding: '10px 16px', borderBottom: '1px solid var(--border)',
                display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 10,
              }}>
                <div style={{ width: 260 }}>
                  <TextInput
                    value={imageSearch}
                    onChange={setImageSearch}
                    placeholder={tr('reg.searchImage')}
                    icon="search"
                  />
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 11.5, color: 'var(--fg-2)' }}>
                  <span className="num">{filteredImages.length} / {images.length} {tr('reg.imagesUnit')}</span>
                  <Button
                    size="xs"
                    variant="outline"
                    icon="refresh-cw"
                    loading={imagesLoading}
                    onClick={() => loadImages(tenantId, selectedRepo, overview && overview.namespace, true)}
                  >
                    {tr('common.refresh')}
                  </Button>
                </div>
              </div>

              {imagesError && (
                <div style={{
                  margin: '10px 16px 0', padding: '8px 12px', borderRadius: 6,
                  background: 'var(--danger-soft)', color: 'var(--danger)', fontSize: 12,
                }}>
                  {imagesError}
                </div>
              )}

              {/* 镜像列表表格 */}
              <div style={{ flex: 1, overflow: 'auto' }}>
                <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
                  <thead>
                    <tr style={{ background: 'var(--bg-2)', color: 'var(--fg-3)', borderBottom: '1px solid var(--border)' }}>
                      <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600 }}>{tr('reg.col.tag')}</th>
                      <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600 }}>Digest</th>
                      <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600, width: 100 }}>{tr('reg.col.state')}</th>
                      <th style={{ textAlign: 'left', padding: '9px 14px', fontWeight: 600, width: 145 }}>{tr('reg.createdAt')}</th>
                      <th style={{ textAlign: 'right', padding: '9px 14px', fontWeight: 600, width: 200 }}>{tr('reg.col.actions')}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {imagesLoading && images.length === 0 ? (
                      <tr><td colSpan={5} style={{ padding: 32, textAlign: 'center', color: 'var(--fg-3)' }}>{tr('reg.loading')}</td></tr>
                    ) : filteredImages.length === 0 ? (
                      <tr><td colSpan={5} style={{ padding: 32, textAlign: 'center', color: 'var(--fg-3)' }}>{tr('reg.noImages')}</td></tr>
                    ) : filteredImages.map(img => (
                      <tr key={img.id} style={{ borderBottom: '1px solid var(--border)' }}>
                        <td style={{ padding: '10px 14px' }}>
                          <span className="mono" style={{
                            fontSize: 11.5, fontWeight: 600, padding: '2px 8px', borderRadius: 6,
                            background: 'var(--accent-soft)', color: 'var(--accent)',
                          }}>
                            {img.version || 'untagged'}
                          </span>
                        </td>
                        <td className="mono" style={{ padding: '10px 14px', color: 'var(--fg-2)', fontSize: 11 }}>
                          {img.digest ? `${img.digest.slice(0, 24)}…` : '—'}
                        </td>
                        <td style={{ padding: '10px 14px' }}>
                          <span style={{
                            fontSize: 10.5, padding: '2px 7px', borderRadius: 999,
                            background: 'var(--success-soft)', color: 'var(--success)', fontWeight: 600,
                          }}>
                            {img.lifecycleState || 'AVAILABLE'}
                          </span>
                        </td>
                        <td className="num" style={{ padding: '10px 14px', color: 'var(--fg-2)', fontSize: 11.5 }}>
                          {formatTime(img.timeCreated)}
                        </td>
                        <td style={{ padding: '10px 14px', textAlign: 'right' }}>
                          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                            {img.pullReference && (
                              <Button
                                size="xs"
                                variant="outline"
                                icon="copy"
                                onClick={() => copyText(`docker pull ${img.pullReference}`, 'pull')}
                              >
                                Pull
                              </Button>
                            )}
                            <Button
                              size="xs"
                              variant="outline"
                              icon="info"
                              onClick={() => openImageDetailModal(img)}
                            >
                              {tr('reg.detail')}
                            </Button>
                            <Button
                              size="xs"
                              variant="danger"
                              icon="trash-2"
                              onClick={() => handleDeleteImage(img)}
                            >
                              {tr('common.delete')}
                            </Button>
                          </div>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
