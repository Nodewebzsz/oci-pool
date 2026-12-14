// 账号配额 · 独立整页
// 由租户列表操作菜单跳入，替代原 useQuotaDrawer 弹窗方案。
// 严格对齐客户端 TenantQuotaView.swift 与 UI_STANDARD.md 第一章标准：
// - 顶部页头：图标对齐为柱状图图标 (bar-chart-3)、标准面包屑导航（租户管理 / 账号配额，统一 16px）、副标题「租户名 · 中文区域」
// - 工具栏：返回列表、缓存设置与刷新
// - 筛选栏：租户下拉、服务类型下拉（计算/块存储/对象存储/MySQL/DBCS/ADB/NoSQL）、查询按钮
// - 数据列表大卡片：表头置顶固定、限额名称（带状态圆点与作用域）、实例类型徽章、总量、已用、可用、进度条、占比
// - 底部分页：左侧状态信息、右侧上一页/下一页/每页条数选择

const { useState: useStateQuota, useMemo: useMemoQuota, useEffect: useEffectQuota, useCallback: useCallbackQuota, useRef: useRefQuota } = React;

function quotaCacheLabel(data) {
  if (!data?.source) return '';
  const modes = { economical: '节省', smart: '智能', realtime: '实时' };
  const source = data.stale ? '历史数据' : data.cached ? '数据库缓存' : data.ociCalls ? 'OCI 查询' : '暂无数据';
  return [modes[data.cacheMode], source, data.cachedAt > 0 && new Date(data.cachedAt).toLocaleString(),
    data.partial && '部分数据暂不可用', data.refreshing && '已安排后台更新'].filter(Boolean).join(' · ');
}

function QuotaCacheSettings({ tenantId, onClear }) {
  const shell = useShell();
  const [stats, setStats] = useStateQuota(null);
  const [settings, setSettings] = useStateQuota(null);
  const [busy, setBusy] = useStateQuota(false);
  const [error, setError] = useStateQuota('');
  useEffectQuota(() => {
    window.ociApi.request('/api/system/quota-cache').then(result => {
      if (!result?.settings) throw new Error('当前后端不支持配额缓存设置');
      setStats(result);
      setSettings(result.settings);
    }).catch(err => setError(err.message));
  }, []);

  async function save(clearScope) {
    const clearing = Boolean(clearScope);
    if (clearing && !await shell.confirm({
      title: clearScope === 'all' ? '清除所有账号的配额缓存？' : '清除当前账号所有区域的配额缓存？',
      message: '下次查询将重新请求 OCI。', confirmLabel: '清除', danger: true,
    })) return;
    setBusy(true);
    setError('');
    try {
      const jsonBody = body => ({
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body),
      });
      const result = clearing
        ? await window.ociApi.request('/api/system/quota-cache/clear', jsonBody(clearScope === 'all' ? { all: true } : { tenantId }))
        : await window.ociApi.request('/api/system/quota-cache', jsonBody(settings));
      if (!result?.settings) throw new Error(result?.message || '缓存设置操作失败');
      setStats(result);
      if (clearing) onClear();
      else shell.closeModal();
      shell.showToast(clearing ? '配额缓存已清除' : '配额缓存设置已保存');
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  const inputStyle = { width: 100, padding: '6px 8px', borderRadius: 5, border: '1px solid var(--border)', background: 'var(--bg-2)', color: 'var(--fg-0)' };
  const row = { display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 10 };
  return (
    <div style={{ display: 'grid', padding: 22, gap: 16, color: 'var(--fg-1)', fontSize: 13 }}>
      {error && <div role="alert" style={{ color: 'var(--danger)' }}>{error}</div>}
      {!settings && !error && <span>正在读取设置…</span>}
      {settings && <>
        <div style={row}>
          <span>刷新模式</span>
          <CustomDropdown width={180} value={settings.mode} disabled={busy}
            onChange={mode => setSettings({ ...settings, mode, usageMinutes: mode === 'realtime' ? 30 : 1440 })}>
            <option value="economical">节省模式</option>
            <option value="smart">智能模式</option>
            <option value="realtime">实时模式</option>
          </CustomDropdown>
        </div>
        <div style={{ color: 'var(--fg-2)', fontSize: 12 }}>
          {settings.mode === 'economical' ? '到期后显示历史数据。首次查询、手动刷新和资源变更时更新。'
            : settings.mode === 'smart' ? '到期后先显示历史数据，访问时在后台更新。' : '访问时等待到期数据更新完成。'}
        </div>
        <label style={row}>目录有效期（天）
          <input type="number" required min="1" max="365" style={inputStyle} value={settings.catalogDays || ''}
            onChange={event => setSettings({ ...settings, catalogDays: Number(event.target.value) })} />
        </label>
        <label style={row}>用量有效期（分钟）
          <input type="number" required min="1" max="525600" style={inputStyle} value={settings.usageMinutes || ''}
            onChange={event => setSettings({ ...settings, usageMinutes: Number(event.target.value) })} />
        </label>
        <div style={{ borderTop: '1px solid var(--border)', paddingTop: 12, lineHeight: 1.8, color: 'var(--fg-2)' }}>
          {stats.snapshots} 份服务快照 · {(stats.bytes / 1024).toFixed(1)} KB · 累计调用 OCI {stats.ociCalls} 次<br />
          最近同步　{stats.lastSync ? new Date(stats.lastSync).toLocaleString() : '暂无记录'}
        </div>
        <div style={row}>
          <Button size="sm" variant="secondary" disabled={busy || !tenantId} onClick={() => save('tenant')}>清除当前账号</Button>
          <Button size="sm" variant="secondary" disabled={busy} onClick={() => save('all')}>清除全部</Button>
          <div style={{ flex: 1 }} />
          <Button size="sm" variant="primary" disabled={busy || !Number.isInteger(settings.catalogDays)
            || settings.catalogDays < 1 || settings.catalogDays > 365 || !Number.isInteger(settings.usageMinutes)
            || settings.usageMinutes < 1 || settings.usageMinutes > 525600} onClick={() => save()}>保存</Button>
        </div>
      </>}
    </div>
  );
}

function TenantQuotaPage({ density, ctx, navigate }) {
  const { t: tr, lang } = useT();
  const shell = useShell();

  const parentTenantId = String(ctx?.tenantId ?? '');
  const requestScope = useRefQuota(null);
  const [tenant, setTenant] = useStateQuota(null);
  const [tenantOptions, setTenantOptions] = useStateQuota([]);
  const [selection, setSelection] = useStateQuota(null);
  const selectedTenantId = selection?.parentId === parentTenantId ? selection.tenantId : '';
  const isResolvingTenant = Boolean(parentTenantId && !selectedTenantId);
  const [service, setService] = useStateQuota('compute');

  const [queryLoading, setLoading] = useStateQuota(false);
  const loading = isResolvingTenant || queryLoading;
  const [error, setError] = useStateQuota(null);
  const [cacheLabel, setCacheLabel] = useStateQuota('');
  const [quotaItems, setItems] = useStateQuota([]);
  const items = isResolvingTenant ? [] : quotaItems;
  const [regionLabel, setRegionLabel] = useStateQuota('');
  const [page, setPage] = useStateQuota(0);
  const [pageSize, setPageSize] = useStateQuota(20);
  const [hasNextPage, setHasNextPage] = useStateQuota(false);
  const [hoveredRowId, setHoveredRowId] = useStateQuota(null);
  // 独立 Always Free 汇总状态（与明细分页、每页条数与服务类型解耦）
  const [summaryData, setSummaryData] = useStateQuota(null);
  const [summaryTenantId, setSummaryTenantId] = useStateQuota('');
  const [summaryQueryLoading, setSummaryLoading] = useStateQuota(false);
  const summaryLoading = isResolvingTenant || summaryQueryLoading;
  const [summaryError, setSummaryError] = useStateQuota('');

  const serviceOptions = useMemoQuota(() => [
    { id: 'compute', title: '计算 (Compute)' },
    { id: 'block-storage', title: '块存储 (Block Storage)' },
    { id: 'object-storage', title: '对象存储 (Object Storage)' },
    { id: 'mysql', title: 'MySQL HeatWave' },
    { id: 'database', title: 'Oracle Database (DBCS)' },
    { id: 'autonomous-database', title: '自治数据库 (ADB)' },
    { id: 'nosql', title: 'NoSQL Database' },
  ], []);

  const serviceTitle = useMemoQuota(() => {
    return serviceOptions.find(s => s.id === service)?.title || service;
  }, [serviceOptions, service]);

  // 推断实例类型（对齐客户端 inferType）
  const inferType = useCallbackQuota((limitName) => {
    if (!limitName) return '';
    const n = limitName.toLowerCase();
    const bm = n.startsWith('bm-') || n.includes('-bm-');
    let arch = null;
    if (n.includes('-a1-') || n.includes('-a2-')) arch = 'Ampere';
    else if (n.includes('-e5-')) arch = 'AMD E5';
    else if (n.includes('-e4-')) arch = 'AMD E4';
    else if (n.includes('-e3-')) arch = 'AMD E3';
    else if (n.includes('-e2-') || n.includes('e2-1-micro')) arch = 'AMD E2';
    else if (n.includes('gpu')) arch = 'GPU';
    else if (n.includes('hpc')) arch = 'HPC';
    else if (n.includes('optimized3')) arch = 'Intel 高频';
    else if (n.includes('-x9-') || n.startsWith('x9-') || n.includes('x9-')) arch = 'Intel X9';
    else if (n.includes('-x8-')) arch = 'Intel X8';
    else if (n.includes('-x7-')) arch = 'Intel X7';
    else if (n.includes('standard3')) arch = 'Intel';
    else if (n.includes('standard2')) arch = 'Intel 旧款';
    else if (n.includes('dense-a4-ax')) arch = 'DenseIO A4 AX';
    else if (n.includes('dense-io') || n.includes('denseio')) arch = 'DenseIO';
    else if (n.includes('autonomous-') || n.includes('-adb-') || n.startsWith('adb-')) arch = 'ADB';
    else if (n.includes('mysql')) arch = 'MySQL';
    else if (n.includes('nosql')) arch = 'NoSQL';
    else if (n.includes('exadata')) arch = 'Exadata';
    else if (n.includes('db-system') || n.includes('db-vcpu') || n.includes('db-node')) arch = 'DBCS';

    if (!arch) return bm ? '裸金属' : '';
    return bm ? `裸金属·${arch}` : arch;
  }, []);

  // 1. 获取当前租户基础信息与区域子租户下拉
  useEffectQuota(() => {
    if (!parentTenantId) return;
    const scope = { initialQueryStarted: false, queryInFlight: false };
    requestScope.current = scope;
    setTenant(null);
    setTenantOptions([]);
    setItems([]);
    setCacheLabel('');
    setPage(0);
    setHasNextPage(false);
    setRegionLabel('');
    setError(null);
    setLoading(false);
    setSummaryData(null);
    setSummaryTenantId('');
    setSummaryError('');
    setSummaryLoading(false);

    window.ociApi.request(`/tenants/regionList/json?tenantId=${encodeURIComponent(parentTenantId)}`)
      .then(rList => {
        if (requestScope.current !== scope) return;
        const normalized = (Array.isArray(rList) ? rList : []).map(row => window.ociTenantRow.normalize(row, REGIONS));
        const root = normalized.find(row => String(row.id) === parentTenantId)
          || normalized.find(row => row.isHomeRegion)
          || normalized[0];
        setTenant(root);
      })
      .catch(() => {});

    window.ociApi.request(`/tenants/listRegions?parentId=${encodeURIComponent(parentTenantId)}`)
      .catch(() => [])
      .then(result => {
        if (requestScope.current !== scope) return;
        const options = (Array.isArray(result) ? result : []).filter(t => t?.id).map(t => {
          const regName = (typeof regionSimpleName === 'function') ? regionSimpleName(t.region) : t.region;
          return {
            id: String(t.id),
            rawName: String(t.tenancyName || t.userName || t.tenantId || t.id),
            regDisplay: regName ? ` · ${regName}` : '',
          };
        });
        setTenantOptions(options.length ? options : [{ id: parentTenantId, rawName: '主账号', regDisplay: '' }]);
        const defaultId = options.find(option => option.id === parentTenantId)?.id ?? options[0]?.id ?? parentTenantId;
        setSelection({ parentId: parentTenantId, tenantId: defaultId });
      });

    return () => { requestScope.current = null; };
  }, [parentTenantId]);

  // 2.0 独立加载 Always Free 汇总（不随明细分页与每页条数变化；显式强刷时透传 refresh=true）
  const loadAlwaysFreeSummary = useCallbackQuota(async (targetTid, force = false) => {
    const scope = requestScope.current;
    const tid = String(targetTid);
    if (!scope) return;
    if (!force && summaryTenantId === tid && summaryData && !summaryData.refreshing && !summaryError) return;
    if (!force && scope.summaryRequest?.tenantId === tid) return;
    const request = { tenantId: tid };
    scope.summaryRequest = request;
    const isCurrent = () => requestScope.current === scope && scope.summaryRequest === request;
    setSummaryLoading(true);
    setSummaryError('');
    if (summaryTenantId !== tid) setSummaryData(null);
    try {
      const refreshQuery = force ? '&refresh=true' : '';
      const res = await window.ociApi.request(`/tenants/quota/always-free-summary?tenantId=${encodeURIComponent(tid)}${refreshQuery}`);
      if (!isCurrent()) return;
      if (!res || res.status === 'error' || res.error) {
        throw new Error(res?.error || '获取汇总失败');
      }
      setSummaryData(res);
      setSummaryTenantId(tid);
    } catch (err) {
      if (!isCurrent()) return;
      setSummaryData(null);
      setSummaryTenantId(tid);
      setSummaryError(err?.message || String(err));
    } finally {
      if (isCurrent()) {
        scope.summaryRequest = null;
        setSummaryLoading(false);
      }
    }
  }, [summaryTenantId, summaryData, summaryError]);

  // 首次查询、切换租户与手动刷新时加载顶部摘要。
  const queryQuota = useCallbackQuota(async (targetPage = 0, targetSize = pageSize, forceRefresh = false) => {
    const scope = requestScope.current;
    const tid = selectedTenantId;
    if (!tid || !scope || scope.queryInFlight) return;
    scope.initialQueryStarted = true;
    scope.queryInFlight = true;
    if (forceRefresh || String(summaryTenantId) !== String(tid) || !summaryData || summaryData.refreshing) {
      loadAlwaysFreeSummary(tid, forceRefresh);
    }

    setLoading(true);
    setCacheLabel('');
    setItems([]); // 查询与翻页时立即清空旧数据，杜绝旧数据与 loading 共存！
    setError(null);
    try {
      const refreshQuery = forceRefresh ? '&refresh=true' : '';
      const res = await window.ociApi.request(
        `/tenants/quota?tenantId=${encodeURIComponent(tid)}&serviceName=${encodeURIComponent(service)}&page=${targetPage}&pageSize=${targetSize}${refreshQuery}`
      );
      if (requestScope.current !== scope) return;
      if (res && res.error) {
        throw new Error(res.error);
      }
      const rawItems = Array.isArray(res?.items) ? res.items : [];
      const parsedItems = rawItems.map((it, idx) => {
        const name = String(it.name || it.limitName || it.resourceName || '—');
        const unknown = it.found === false;
        const scope = unknown ? '暂不可用' : it.stale ? '历史数据' : String(it.scope || it.availabilityDomain || '');
        const totalV = Number(it.total || it.limit || it.value || 0);
        const usedV = Number(it.used || it.usedQuota || 0);
        const availV = Number(it.available || it.availableQuota || it.remaining || 0);
        const pct = totalV > 0 ? Math.min(100, Math.round((usedV / totalV) * 100)) : 0;
        const typeStr = inferType(name);
        return {
          id: `${name}-${scope}-${idx}`,
          name,
          scope,
          unknown,
          total: unknown ? '—' : String(it.total || it.limit || it.value || totalV),
          used: unknown ? '—' : String(it.used || it.usedQuota || usedV),
          available: unknown ? '—' : String(it.available || it.availableQuota || it.remaining || availV),
          totalValue: totalV,
          usedValue: usedV,
          availableValue: availV,
          percent: pct,
          instanceType: typeStr,
        };
      });

      setCacheLabel(quotaCacheLabel(res));
      setItems(parsedItems);
      setPage(Number(res?.page ?? targetPage));
      setHasNextPage(Boolean(res?.hasNextPage));
      setRegionLabel(String(res?.region || res?.regionEn || ''));
    } catch (err) {
      if (requestScope.current !== scope) return;
      setItems([]);
      const msg = err?.message || String(err);
      setError(msg);
      shell.showToast(`查询配额失败：${msg}`, { kind: 'error' });
    } finally {
      if (requestScope.current === scope) {
        scope.queryInFlight = false;
        setLoading(false);
      }
    }
  }, [selectedTenantId, service, pageSize, inferType, shell, loadAlwaysFreeSummary, summaryTenantId, summaryData]);

  useEffectQuota(() => {
    if (selectedTenantId && requestScope.current && !requestScope.current.initialQueryStarted) {
      queryQuota(0);
    }
  }, [selectedTenantId, queryQuota]);

  // 切换每页条数
  const handlePageSizeChange = (newSize) => {
    setPageSize(newSize);
    queryQuota(0, newSize);
  };

  const hasTypeColumn = useMemoQuota(() => {
    return items.some(it => Boolean(it.instanceType));
  }, [items]);

  // 格式化副标题（联动全局隐私脱敏）
  const tenantSubtitle = useMemoQuota(() => {
    if (!tenant) return '';
    const rawName = getTenantName(tenant) || tenant.userName || tenant.id || '';
    const tName = shell.privacyMasked && window.maskName ? window.maskName(rawName) : rawName;
    const reg = getTenantRegion(tenant) || '';
    const regName = (typeof regionSimpleName === 'function') ? regionSimpleName(reg) : reg;
    return regName ? `${tName} · ${regName}` : tName;
  }, [tenant, shell.privacyMasked]);

  // 状态点与进度条颜色
  const getUsageColor = (pct) => {
    if (pct >= 90) return 'var(--danger)';
    if (pct >= 60) return 'var(--orange)';
    return 'var(--accent)';
  };

  const getAvailColor = (item) => {
    if (item.availableValue <= 0) return 'var(--danger)';
    if (item.totalValue > 0 && item.availableValue < item.totalValue * 0.2) return 'var(--orange)';
    return 'var(--accent)';
  };

  // Always Free 三格摘要（独立汇总接口，不随分页或每页条数改变；明确区分未查询/加载中/失败/实时占用与免费基准/服务限额）
  const alwaysFreeSummary = useMemoQuota(() => {
    const currentTid = String(selectedTenantId || ctx?.tenantId || '');
    const matched = summaryTenantId === currentTid ? summaryData : null;
    const errText = summaryTenantId === currentTid ? summaryError : '';

    let armValue, armSub, armTint;
    if (summaryLoading && !matched) {
      armValue = '查询中…';
      armSub = '免费基准 4 核 · 24 GB';
      armTint = 'var(--cyan)';
    } else if (errText) {
      armValue = '查询失败';
      armSub = errText;
      armTint = 'var(--danger)';
    } else if (matched?.armCore?.found) {
      const c = matched.armCore;
      const m = matched.armMemory;
      armValue = `已用 ${c.used} 核（免费基准 ${c.freeBaseline || 4} 核）`;
      armSub = m?.found
        ? `服务限额 ${c.total} 核 · 内存已用 ${m.used} GB（基准 ${m.freeBaseline || 24} GB / 限额 ${m.total} GB）`
        : `服务限额 ${c.total} 核 · 可用 ${c.available} 核`;
      armTint = Number(c.used) >= Number(c.freeBaseline || 4) ? 'var(--orange)' : 'var(--cyan)';
    } else {
      armValue = matched ? '暂不可用' : '未查询 · 基准 4 OCPU';
      armSub = 'Always Free 免费基准 4 核 · 24 GB';
      armTint = 'var(--cyan)';
    }

    let storageValue, storageSub, storageTint;
    if (summaryLoading && !matched) {
      storageValue = '查询中…';
      storageSub = '免费基准 200 GB';
      storageTint = 'var(--accent)';
    } else if (errText) {
      storageValue = '查询失败';
      storageSub = '点击刷新重试汇总';
      storageTint = 'var(--danger)';
    } else if (matched?.blockStorage?.found) {
      const s = matched.blockStorage;
      storageValue = `已用 ${s.used} GB（免费基准 ${s.freeBaseline || 200} GB）`;
      storageSub = `服务限额 ${s.total} GB · 可用 ${s.available} GB（跨引导卷与块卷）`;
      storageTint = Number(s.used) >= Number(s.freeBaseline || 200) ? 'var(--orange)' : 'var(--accent)';
    } else if (matched) {
      storageValue = '未返回块存储限额';
      storageSub = 'Always Free 免费基准 200 GB';
      storageTint = 'var(--fg-2)';
    } else {
      storageValue = '未查询 · 基准 200 GB';
      storageSub = 'Always Free 引导卷与块存储池基准 200 GB';
      storageTint = 'var(--accent)';
    }

    const regionCount = Math.max(1, tenantOptions.length || 0);
    const activeReg = matched?.region || regionLabel || (tenant ? (getTenantRegion(tenant) || '主区域') : '当前区域');
    const planLabel = tenant?.accountTypeName || tenant?.accountType || 'Always Free / 标准';
    const statusText = summaryLoading
      ? '汇总查询中…'
      : (errText ? '汇总失败' : (matched ? (quotaCacheLabel(matched) || '配额汇总') : '未查询'));
    const statusColor = errText ? 'var(--danger)' : (matched ? 'var(--accent)' : 'var(--fg-3)');

    return {
      planLabel,
      statusText,
      statusColor,
      cards: [
        { title: 'ARM 算力 (Ampere A1)', value: armValue, sub: armSub, tint: armTint, icon: 'cpu' },
        { title: '块存储池 (Block Volume)', value: storageValue, sub: storageSub, tint: storageTint, icon: 'hard-drive' },
        { title: '已纳管区域', value: `${regionCount} 区域`, sub: `当前：${activeReg}`, tint: 'var(--info)', icon: 'globe' },
      ],
    };
  }, [selectedTenantId, ctx?.tenantId, summaryTenantId, summaryData, summaryLoading, summaryError, tenantOptions, regionLabel, tenant]);

  return (
    <div style={{
      display: 'flex', flexDirection: 'column', gap: 16,
      padding: 16, minHeight: '100%', flexShrink: 0,
    }}>
      {/* ── 1. 顶部页头 · 严格对齐客户端 PageScaffold ─────────────── */}
      <div style={{
        padding: '14px 20px',
        background: 'var(--bg-1)',
        border: '1px solid var(--border)',
        borderRadius: 8,
        display: 'flex', alignItems: 'center', justifyContent: 'space-between',
        gap: 16, flexShrink: 0,
      }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 12, minWidth: 0 }}>
          <div style={{
            width: 32, height: 32, borderRadius: 8,
            background: 'color-mix(in oklab, var(--accent) 18%, transparent)',
            color: 'var(--accent)',
            display: 'flex', alignItems: 'center', justifyContent: 'center',
            flexShrink: 0,
          }}>
            <Icon name="bar-chart-3" size={16} />
          </div>
          <div style={{ minWidth: 0 }}>
            {/* 面包屑导航：与主标题同字体同字号，通过颜色与字重清晰区分层级 */}
            <div style={{
              display: 'inline-flex',
              alignItems: 'baseline',
              gap: 8,
              lineHeight: 1.15,
              fontFamily: 'var(--font-serif)',
              fontSize: 'var(--page-title-size)',
              letterSpacing: -0.3,
            }}>
              <span
                onClick={() => navigate('tenants')}
                style={{
                  color: 'var(--fg-2)',
                  fontWeight: 400,
                  cursor: 'pointer',
                  transition: 'color 120ms',
                }}
                onMouseEnter={e => e.currentTarget.style.color = 'var(--accent)'}
                onMouseLeave={e => e.currentTarget.style.color = 'var(--fg-2)'}
              >
                {tr('app.f0f7e8')}
              </span>
              <span style={{ color: 'var(--fg-3)', fontSize: '0.78em', fontWeight: 300, opacity: 0.65 }}>/</span>
              <span style={{
                color: 'var(--fg-0)',
                fontWeight: 'var(--page-title-weight)',
              }}>
                账号配额
              </span>
            </div>
            {/* 副标题：完整租户名 · 中文区域名 */}
            <div style={{ fontSize: 12, color: 'var(--fg-3)', marginTop: 4 }}>
              {tenantSubtitle}
            </div>
          </div>
        </div>

        {/* 顶部工具栏操作：返回列表、缓存设置与刷新 */}
        <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexShrink: 0 }}>
          <Button variant="secondary" size="sm" icon="arrow-left" onClick={() => navigate('tenants')}>
            返回列表
          </Button>
          <Button variant="secondary" size="sm" icon="settings-2" disabled={loading || summaryLoading}
            onClick={() => shell.openModal({
              title: '配额缓存设置', subtitle: '适用于连接此后端的所有客户端', width: 470,
              body: <QuotaCacheSettings tenantId={selectedTenantId} onClear={() => {
                setItems([]);
                setRegionLabel('');
                setSummaryData(null);
                setSummaryTenantId('');
                setCacheLabel('');
                setHasNextPage(false);
                setPage(0);
              }} />,
            })}>缓存设置</Button>
          <Button variant="secondary" size="sm" icon="refresh-cw" loading={loading || summaryLoading} onClick={() => queryQuota(page, pageSize, true)}>
            刷新
          </Button>
        </div>
      </div>

      {/* ── 2. 错误横幅 ───────────────────────────────────────── */}
      {error && (
        <div style={{
          padding: '10px 14px',
          background: 'color-mix(in oklab, var(--danger) 12%, transparent)',
          border: '1px solid var(--danger)',
          borderRadius: 8,
          display: 'flex', alignItems: 'center', justifyContent: 'space-between',
          color: 'var(--danger)', fontSize: 12, flexShrink: 0,
        }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            <Icon name="alert-triangle" size={15} style={{ flexShrink: 0 }} />
            <div>
              <span style={{ fontWeight: 600 }}>查询配额失败：</span>
              <span style={{ opacity: 0.9 }}>{error}</span>
            </div>
          </div>
          <Button size="xs" variant="outline" onClick={() => queryQuota(page)}>重试</Button>
        </div>
      )}

      {/* ── 3. Always Free 免费额度透视三卡摘要（对齐 iOS） ─────── */}
      <div style={{
        padding: '12px 16px',
        background: 'var(--bg-1)',
        border: '1px solid var(--border)',
        borderRadius: 8,
        display: 'flex', flexDirection: 'column', gap: 10, flexShrink: 0,
      }}>
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 10 }}>
          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 7, fontSize: 12.5, fontWeight: 600, color: 'var(--fg-0)' }}>
            <Icon name="shield-check" size={14} style={{ color: 'var(--accent)' }} />
            <span>Always Free 免费额度透视</span>
          </div>
          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
            <span style={{
              padding: '2px 8px', borderRadius: 999, fontSize: 10.5, fontWeight: 600,
              background: `color-mix(in oklab, ${alwaysFreeSummary.statusColor} 14%, transparent)`,
              color: alwaysFreeSummary.statusColor,
            }}>
              {alwaysFreeSummary.statusText}
            </span>
            <span style={{
              padding: '2px 8px', borderRadius: 999, fontSize: 11, fontWeight: 600,
              background: 'color-mix(in oklab, var(--accent) 14%, transparent)',
              color: 'var(--accent)',
            }}>
              {alwaysFreeSummary.planLabel}
            </span>
          </div>
        </div>
        <div style={{
          display: 'grid',
          gridTemplateColumns: 'repeat(3, minmax(0, 1fr))',
          gap: 10,
        }}>
          {alwaysFreeSummary.cards.map((c, idx) => (
            <div key={idx} style={{
              padding: '10px 12px',
              background: 'var(--bg-2)',
              border: '1px solid var(--border)',
              borderRadius: 7,
              display: 'flex', flexDirection: 'column', gap: 4, minWidth: 0,
            }}>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6 }}>
                <span style={{ fontSize: 11, color: 'var(--fg-2)', fontWeight: 500 }}>{c.title}</span>
                <Icon name={c.icon} size={13} style={{ color: c.tint }} />
              </div>
              <div className="mono" style={{ fontSize: 16, fontWeight: 700, color: c.tint, lineHeight: 1.2 }}>
                {c.value}
              </div>
              <div style={{
                fontSize: 10.5, color: 'var(--fg-3)',
                overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap',
              }} title={c.sub}>
                {c.sub}
              </div>
            </div>
          ))}
        </div>
      </div>

      {/* ── 4. 筛选栏（Filter Bar） ───────────────────────────── */}
      <div style={{
        padding: '10px 16px',
        background: 'var(--bg-1)',
        border: '1px solid var(--border)',
        borderRadius: 8,
        display: 'flex', alignItems: 'center', justifyContent: 'space-between',
        gap: 14, flexShrink: 0,
      }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
          {tenantOptions.length > 0 && (
            <div style={{ width: 240 }}>
              <CustomDropdown
                value={selectedTenantId}
                onChange={val => setSelection({ parentId: parentTenantId, tenantId: val })}
                disabled={loading}
                height={32}
                width="100%"
              >
                {tenantOptions.map(o => {
                  const shownName = shell.privacyMasked && window.maskName && o.rawName !== '主账号'
                    ? window.maskName(o.rawName)
                    : o.rawName;
                  return <option key={o.id} value={o.id}>{`${shownName}${o.regDisplay || ''}`}</option>;
                })}
              </CustomDropdown>
            </div>
          )}

          <div style={{ width: 220 }}>
            <CustomDropdown
              value={service}
              onChange={val => setService(val)}
              disabled={loading}
              height={32}
              width="100%"
            >
              {serviceOptions.map(s => (
                <option key={s.id} value={s.id}>{s.title}</option>
              ))}
            </CustomDropdown>
          </div>
        </div>

        <Button
          size="sm"
          variant="primary"
          icon="search"
          loading={loading}
          onClick={() => queryQuota(0)}
        >
          查询
        </Button>
      </div>

      {/* ── 4. 配额数据列表大卡片（UI_STANDARD.md 第一章） ──────── */}
      <div style={{
        background: 'var(--bg-1)',
        border: '1px solid var(--border)',
        borderRadius: 8,
        display: 'flex', flexDirection: 'column',
        overflow: 'hidden', flexShrink: 0,
      }}>
        {cacheLabel && <div style={{ padding: '9px 14px', color: 'var(--fg-2)', fontSize: 12, borderBottom: '1px solid var(--border)' }}>{cacheLabel}</div>}
        <div style={{ overflowX: 'auto' }}>
          <table style={{ width: '100%', borderCollapse: 'separate', borderSpacing: 0, fontSize: 12 }}>
            <thead>
              <tr>
                <th style={{
                  textAlign: 'center', padding: '9px 14px', minWidth: 220,
                  background: 'var(--bg-2)', color: 'var(--fg-2)',
                  fontSize: 11, fontWeight: 600,
                  borderBottom: '1px solid var(--border)',
                  position: 'sticky', top: 0, zIndex: 1,
                }}>
                  限额名称
                </th>
                {hasTypeColumn && (
                  <th style={{
                    textAlign: 'center', padding: '9px 14px', width: 96,
                    background: 'var(--bg-2)', color: 'var(--fg-2)',
                    fontSize: 11, fontWeight: 600,
                    borderBottom: '1px solid var(--border)',
                    position: 'sticky', top: 0, zIndex: 1,
                  }}>
                    实例类型
                  </th>
                )}
                <th style={{
                  textAlign: 'center', padding: '9px 14px', width: 64,
                  background: 'var(--bg-2)', color: 'var(--fg-2)',
                  fontSize: 11, fontWeight: 600,
                  borderBottom: '1px solid var(--border)',
                  position: 'sticky', top: 0, zIndex: 1,
                }}>
                  总量
                </th>
                <th style={{
                  textAlign: 'center', padding: '9px 14px', width: 64,
                  background: 'var(--bg-2)', color: 'var(--fg-2)',
                  fontSize: 11, fontWeight: 600,
                  borderBottom: '1px solid var(--border)',
                  position: 'sticky', top: 0, zIndex: 1,
                }}>
                  已用
                </th>
                <th style={{
                  textAlign: 'center', padding: '9px 14px', width: 64,
                  background: 'var(--bg-2)', color: 'var(--fg-2)',
                  fontSize: 11, fontWeight: 600,
                  borderBottom: '1px solid var(--border)',
                  position: 'sticky', top: 0, zIndex: 1,
                }}>
                  可用
                </th>
                <th style={{
                  textAlign: 'center', padding: '9px 14px', width: 130,
                  background: 'var(--bg-2)', color: 'var(--fg-2)',
                  fontSize: 11, fontWeight: 600,
                  borderBottom: '1px solid var(--border)',
                  position: 'sticky', top: 0, zIndex: 1,
                }}>
                  进度条
                </th>
                <th style={{
                  textAlign: 'center', padding: '9px 14px', width: 56,
                  background: 'var(--bg-2)', color: 'var(--fg-2)',
                  fontSize: 11, fontWeight: 600,
                  borderBottom: '1px solid var(--border)',
                  position: 'sticky', top: 0, zIndex: 1,
                }}>
                  占比
                </th>
              </tr>
            </thead>
            <tbody style={{ opacity: (loading && items.length > 0) ? 0.6 : 1, transition: 'opacity 120ms' }}>
              {loading && items.length === 0 ? (
                <tr>
                  <td colSpan={hasTypeColumn ? 7 : 6} style={{ padding: 48, textAlign: 'center', color: 'var(--fg-3)' }}>
                    <div style={{ display: 'inline-flex', alignItems: 'center', gap: 10 }}>
                      <Icon name="loader-2" size={18} className="spin" style={{ opacity: 0.6 }} />
                      <span style={{ fontSize: 13 }}>加载配额数据…</span>
                    </div>
                  </td>
                </tr>
              ) : items.length === 0 ? (
                <tr>
                  <td colSpan={hasTypeColumn ? 7 : 6} style={{ padding: 0 }}>
                    <EmptyState
                      icon="bar-chart-2"
                      title={error ? '查询失败' : (regionLabel ? '该服务暂无配额数据' : '请先查询配额')}
                      subtitle={error ? error : (regionLabel ? '未查询到当前服务的配额指标，可尝试切换其他服务' : '选择租户和服务类型后点击「查询」')}
                      actionLabel={error ? '重试' : '立即查询'}
                      onAction={() => queryQuota(0)}
                    />
                  </td>
                </tr>
              ) : (
                items.map((row, idx) => {
                  const isHovered = hoveredRowId === row.id;
                  const usageColor = getUsageColor(row.percent);
                  const availColor = getAvailColor(row);
                  return (
                    <tr
                      key={row.id}
                      onMouseEnter={() => setHoveredRowId(row.id)}
                      onMouseLeave={() => setHoveredRowId(null)}
                      style={{
                        background: isHovered
                          ? 'color-mix(in oklab, var(--accent) 8%, transparent)'
                          : (idx % 2 === 1 ? 'color-mix(in oklab, var(--bg-2) 35%, transparent)' : 'transparent'),
                        transition: 'background 120ms ease-in-out',
                      }}
                    >
                      {/* 限额名称 */}
                      <td style={{ padding: '8px 14px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                          <span style={{
                            width: 6, height: 6, borderRadius: '50%',
                            background: usageColor, flexShrink: 0,
                          }} />
                          <div style={{ minWidth: 0 }}>
                            <div style={{
                              fontWeight: 500, color: 'var(--fg-0)', fontSize: 12,
                              overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap',
                            }} title={row.name}>
                              {row.name}
                            </div>
                            {row.scope && (
                              <div style={{
                                fontSize: 10.5, color: 'var(--fg-3)', marginTop: 2,
                                overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap',
                              }} title={row.scope}>
                                {row.scope}
                              </div>
                            )}
                          </div>
                        </div>
                      </td>

                      {/* 实例类型 */}
                      {hasTypeColumn && (
                        <td style={{ padding: '8px 14px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                          {row.instanceType ? (
                            <span style={{
                              padding: '2px 6px', borderRadius: 4, fontSize: 10, fontWeight: 600,
                              background: 'color-mix(in oklab, var(--accent) 12%, transparent)',
                              border: '1px solid color-mix(in oklab, var(--accent) 30%, transparent)',
                              color: 'var(--accent)',
                            }}>
                              {row.instanceType}
                            </span>
                          ) : (
                            <span style={{ color: 'var(--fg-3)' }}>—</span>
                          )}
                        </td>
                      )}

                      {/* 总量 */}
                      <td style={{ padding: '8px 14px', textAlign: 'center', borderBottom: '1px solid var(--border)', color: 'var(--fg-2)', fontFamily: 'var(--font-mono)' }}>
                        {row.total || '—'}
                      </td>

                      {/* 已用 */}
                      <td style={{ padding: '8px 14px', textAlign: 'center', borderBottom: '1px solid var(--border)', color: 'var(--fg-2)', fontFamily: 'var(--font-mono)' }}>
                        {row.used || '—'}
                      </td>

                      {/* 可用 */}
                      <td style={{
                        padding: '8px 14px', textAlign: 'center', borderBottom: '1px solid var(--border)',
                        color: availColor, fontWeight: 600, fontFamily: 'var(--font-mono)',
                      }}>
                        {row.available || '—'}
                      </td>

                      {/* 进度条 */}
                      <td style={{ padding: '8px 14px', borderBottom: '1px solid var(--border)' }}>
                        <div style={{
                          height: 6, background: 'var(--bg-3)', borderRadius: 3,
                          overflow: 'hidden', border: '1px solid var(--border)',
                        }}>
                          <div style={{
                            width: `${row.percent}%`, height: '100%',
                            background: usageColor, borderRadius: 3,
                            transition: 'width 240ms ease-out',
                          }} />
                        </div>
                      </td>

                      {/* 占比 */}
                      <td style={{
                        padding: '8px 14px', textAlign: 'center', borderBottom: '1px solid var(--border)',
                        fontWeight: 600, fontSize: 12, color: usageColor, fontFamily: 'var(--font-mono)',
                      }}>
                        {row.unknown ? '—' : `${row.percent}%`}
                      </td>
                    </tr>
                  );
                }))}
              </tbody>
            </table>
          </div>

        {/* ── 5. 底部固定分页条（UI_STANDARD.md 第一章） ──────────── */}
        {items.length > 0 && (
          <div style={{
            padding: '10px 16px',
            background: 'var(--bg-1)',
            borderTop: '1px solid var(--border)',
            display: 'flex', alignItems: 'center', justifyContent: 'space-between',
            gap: 12, flexShrink: 0,
          }}>
            <div style={{ fontSize: 12, color: 'var(--fg-2)' }}>
              {regionLabel ? `${regionLabel} · ` : ''}{serviceTitle} · 第 {page + 1} 页，共 {items.length} 条
            </div>

            <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
              <Button
                size="sm"
                variant="secondary"
                icon="chevron-left"
                disabled={page <= 0 || loading}
                onClick={() => queryQuota(page - 1)}
              >
                上一页
              </Button>

              <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 12 }}>
                <span style={{ fontWeight: 600, color: 'var(--fg-0)' }}>第 {page + 1} 页</span>
                <span style={{ color: 'var(--border)' }}>|</span>
                <span style={{ color: 'var(--fg-3)' }}>每页</span>
                <select
                  value={pageSize}
                  onChange={e => handlePageSizeChange(Number(e.target.value))}
                  style={{
                    padding: '3px 8px', borderRadius: 4,
                    background: 'var(--bg-2)', border: '1px solid var(--border)',
                    color: 'var(--fg-0)', fontSize: 12, cursor: 'pointer',
                  }}
                >
                  <option value={10}>10</option>
                  <option value={20}>20</option>
                  <option value={50}>50</option>
                </select>
                <span style={{ color: 'var(--fg-3)' }}>条</span>
              </div>

              <Button
                size="sm"
                variant="secondary"
                icon="chevron-right"
                disabled={!hasNextPage || loading}
                onClick={() => queryQuota(page + 1)}
              >
                下一页
              </Button>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}

// 暴露到全局，供 app.jsx 挂载到 PAGES 路由表
if (typeof window !== 'undefined') {
  window.TenantQuotaPage = TenantQuotaPage;
}
