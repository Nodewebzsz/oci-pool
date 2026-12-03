// Instance action hooks — for the "..." menu and top toolbar on the Instances page.

/**
 * 按 OCI 官方 Block Volume 性能规范估算引导卷理论持续 IOPS 与吞吐量（与 Mac / iOS 三端完全一致）
 * - 0 VPU (Lower Cost): 2 IOPS/GB (上限 3,000), 0.24 MB/s/GB (上限 24 MB/s)
 * - 1~10 VPU (Balanced): 60 IOPS/GB (上限 25,000), 0.48 MB/s/GB (上限 480 MB/s)
 * - 11~20 VPU (Higher): 75 IOPS/GB (上限 35,000), 0.68 MB/s/GB (上限 480 MB/s)
 * - 21~120 VPU (UHP): iopsPerGB = 75 + (vpu - 20) * 1.5 (上限 300,000), mbPerGB = iopsPerGB * 0.008 (上限 2,680 MB/s)
 */
function estimateBootVolumePerf(diskGB, vpuVal) {
  const gb = Number(diskGB);
  if (!Number.isFinite(gb) || gb <= 0) return null;
  const rawVpu = (vpuVal === '' || vpuVal === null || vpuVal === undefined) ? 10 : Number(vpuVal);
  const vpu = Number.isFinite(rawVpu) ? Math.max(0, Math.min(120, Math.round(rawVpu))) : 10;
  let iopsPerGb, maxIops, mbPerGb, maxMb;
  if (vpu === 0) {
    iopsPerGb = 2; maxIops = 3000; mbPerGb = 0.24; maxMb = 24;
  } else if (vpu <= 10) {
    iopsPerGb = 60; maxIops = 25000; mbPerGb = 0.48; maxMb = 480;
  } else if (vpu <= 20) {
    iopsPerGb = 75; maxIops = 35000; mbPerGb = 0.68; maxMb = 480;
  } else {
    iopsPerGb = 75 + (vpu - 20) * 1.5;
    mbPerGb = iopsPerGb * 0.008;
    maxIops = 300000;
    maxMb = 2680;
  }
  return {
    vpu,
    iops: Math.min(maxIops, Math.round(gb * iopsPerGb)),
    throughput: Math.min(maxMb, Math.round(gb * mbPerGb)),
  };
}

function InstanceIpReputationCard({ ip }) {
  const shell = useShell();
  const cleanIp = String(ip || '').split(/[\s,]+/)[0]?.trim() || '';
  const hasValidIp = !!cleanIp && cleanIp !== '—' && cleanIp !== '-';
  const [state, setState] = React.useState({ loading: false, error: '', data: null });

  const load = React.useCallback(async (refresh) => {
    if (!hasValidIp) return;
    setState(s => ({ ...s, loading: true, error: '' }));
    try {
      const res = await window.ociServices.instance.ipReputation({ ip: cleanIp, refresh: !!refresh });
      if (res && res.success === false) {
        throw new Error(res.message || 'IP 纯净度检测失败');
      }
      const d = (res && res.data) ? res.data : res;
      setState({ loading: false, error: '', data: d || null });
      if (refresh && d) {
        const msg = d.riskEvaluated && d.score != null
          ? `IP 纯净度已刷新：${d.score}/100（${d.scoreLevel || ''}）`
          : `IP 归属已刷新：${d.scoreLevel || '风险受限'}（${d.riskLevel || '风险未知'}）`;
        shell.showToast(msg, { kind: 'success' });
      }
    } catch (e) {
      const errMsg = e?.message || '查询 IP 纯净度失败';
      setState(s => ({ ...s, loading: false, error: errMsg }));
      if (refresh) shell.showToast(errMsg, { kind: 'error' });
    }
  }, [cleanIp, hasValidIp, shell]);

  React.useEffect(() => {
    load(false);
  }, [load]);

  const d = state.data;
  const riskEvaluated = !!(d && d.riskEvaluated && d.score != null);
  const scoreColor = !d
    ? 'var(--fg-3)'
    : (!riskEvaluated
      ? 'var(--orange)'
      : (d.score >= 85 ? 'var(--accent)' : (d.score >= 65 ? 'var(--cyan)' : (d.score >= 45 ? 'var(--orange)' : 'var(--danger)'))));

  const abuseColor = !d || !riskEvaluated || d.abuseScore == null
    ? 'var(--orange)'
    : (d.abuseScore <= 15 ? 'var(--accent)' : (d.abuseScore <= 40 ? 'var(--orange)' : 'var(--danger)'));

  const typeAndNative = d
    ? `${d.ipType || '未知属性'}${d.nativeLabel ? ` · ${d.nativeLabel}` : ''}${d.asn ? ` (${d.asn})` : ''}`
    : '';

  return (
    <div style={{
      marginTop: 12, padding: 12, borderRadius: 8,
      background: 'var(--bg-2)', border: '1px solid var(--border)',
      display: 'flex', flexDirection: 'column', gap: 8,
    }}>
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 7, minWidth: 0 }}>
          <Icon name={d && !riskEvaluated ? 'alert-triangle' : 'shield-check'} size={14} style={{ color: scoreColor, flexShrink: 0 }} />
          <span className="mono" style={{ fontSize: 12.5, fontWeight: 700, color: 'var(--fg-0)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
            {!hasValidIp
              ? '无公网 IP · 暂不可检测'
              : (d
                ? (riskEvaluated
                  ? `IP 纯净度评分 ${d.score}/100 · ${d.scoreLevel || ''}`
                  : `IP 归属画像 · ${d.scoreLevel || '风险受限'}`)
                : (state.loading ? '正在检测公网 IP 纯净度与滥用分…' : (state.error ? 'IP 纯净度检测暂不可用' : 'IP 纯净度待检测')))}
          </span>
        </div>
        <Button size="sm" variant="ghost" icon="refresh-cw" loading={state.loading} disabled={!hasValidIp}
          onClick={() => load(true)}>
          {state.error && !d ? '重试' : '重新检测'}
        </Button>
      </div>

      {state.error && !d && (
        <div style={{ fontSize: 11, color: 'var(--fg-3)' }}>原因：{state.error}</div>
      )}

      {d && (
        <>
          <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
            <span style={{
              display: 'inline-flex', alignItems: 'center', gap: 6,
              padding: '4px 9px', borderRadius: 6, fontSize: 11.5, fontWeight: 500,
              background: 'var(--bg-1)', border: '1px solid var(--border)', color: 'var(--fg-0)',
            }}>
              <span style={{ width: 6, height: 6, borderRadius: '50%', background: d.isNative === true ? 'var(--accent)' : 'var(--orange)' }} />
              {typeAndNative}
            </span>
            <span className="mono" style={{
              display: 'inline-flex', alignItems: 'center', gap: 5,
              padding: '4px 9px', borderRadius: 6, fontSize: 11.5, fontWeight: 600,
              background: 'var(--bg-1)', border: '1px solid var(--border)', color: abuseColor,
            }}>
              <Icon name={riskEvaluated && d.abuseScore <= 15 ? 'shield-check' : 'alert-triangle'} size={11.5} />
              {riskEvaluated && d.abuseScore != null
                ? `滥用分 ${d.abuseScore} (${d.riskLevel || ''})`
                : `风险指标缺失 (${d.riskLevel || '风险未知'})`}
            </span>
          </div>
          <div className="mono" style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 10.5, color: 'var(--fg-3)', gap: 8 }}>
            <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
              {d.org ? `${d.org} · 数据源: ${d.provider || '—'}` : `数据源: ${d.provider || '—'}`}
            </span>
            <span style={{ flexShrink: 0 }}>{d.cached ? '缓存命中' : '实时检测'}</span>
          </div>
        </>
      )}
    </div>
  );
}

function useInstanceDetailDrawer() {
  const shell = useShell();
  const { lang } = useT();
  return React.useCallback((inst) => {
    const runAction = makeInstanceActionRunner(shell, inst);
    const copyText = async (text, label) => {
      try { await navigator.clipboard.writeText(String(text)); shell.showToast(tr('inst.f5a3a8').replace('{0}',label), { kind: 'success' }); }
      catch { shell.showToast(tr('inst.41da1c'), { kind: 'warn' }); }
    };
    const perf = estimateBootVolumePerf(inst.disk, inst.vpu);
    const openSecurity = () => {
      if (typeof showSecurityModal === 'function' && inst.tenantId) {
        const tenantObj = { id: inst.tenantId, tenantId: inst.tenantId, name: inst.tenantName, region: inst.region };
        shell.closeDrawer();
        showSecurityModal(shell, tenantObj, tenantObj);
      } else {
        shell.showToast('当前实例缺少所属租户信息，无法打开安全规则', { kind: 'warn' });
      }
    };
    shell.openDrawer({
      title: inst.name,
      subtitle: <span><span className="mono">{shell.privacyMasked && window.maskName ? window.maskName(inst.tenantName || '') : (inst.tenantName || '')}</span> · <RegionBadge code={inst.region} lang={lang} style={{ display: 'inline-flex' }} /></span>,
      icon: 'server',
      iconColor: 'var(--cyan)',
      statusDot: inst.status,
      width: 700,
      body: (
        <div>
          <SectionLabel>{tr('inst.9c0f66')}</SectionLabel>
          <KVList columns={2} items={[
            { label: 'Shape', value: <span className="mono">{inst.shape || '—'}</span> },
            { label: tr('inst.0eaa6a'), value: <span className="mono">{getInstanceArch(inst)}</span> },
            { label: 'OCPU', value: <span className="mono">{getInstanceCpu(inst)}</span> },
            { label: tr('inst.993255'), value: <span className="mono">{getInstanceMem(inst)} GB</span> },
            { label: tr('inst.4f5537'), value: <span className="mono">{Number(inst.disk) > 0 ? `${inst.disk} GB` : '—'}</span> },
            { label: 'VPU / 理论性能估算', value: <span className="mono">{perf ? `${perf.vpu} VPU · 理论估算 ${perf.iops.toLocaleString('en-US')} IOPS · ${perf.throughput.toLocaleString('en-US')} MB/s` : `${inst.vpu ?? 10} VPU · —`}</span> },
          ]} />

          <SectionLabel style={{ marginTop: 18 }}>{tr('inst.7ddbe1')}</SectionLabel>
          <KVList columns={2} items={[
            { label: tr('inst.883217'), value: <span className="mono" style={{ color: 'var(--cyan)' }}>{getInstanceIp(inst)}</span> },
            { label: 'IPv6', value: inst.ipv6 === 'enabled' ? <span style={{ color: 'var(--accent)' }}>{inst.ipv6Addresses || tr('inst.53ace4')}</span> : <span style={{ color: 'var(--fg-3)' }}>{tr('inst.463776')}</span> },
            { label: 'VCN', value: <span className="mono">{inst.vcnId || '—'}</span> },
            { label: tr('inst.7d45d5'), value: <span className="mono">{inst.subnetId || '—'}</span> },
          ]} />

          <InstanceIpReputationCard ip={getInstanceIp(inst)} />

          <SectionLabel style={{ marginTop: 18 }}>OCID</SectionLabel>
          <div style={{ display: 'flex', gap: 6, alignItems: 'stretch' }}>
            <div className="mono" style={{
              flex: 1,
              padding: '8px 10px',
              background: 'var(--bg-2)', border: '1px solid var(--border)',
              borderRadius: 6, fontSize: 10.5, color: 'var(--fg-2)',
              overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap',
            }}>{inst.instanceId ?? '—'}</div>
            <Button size="sm" variant="outline" icon="copy" disabled={!inst.instanceId} onClick={() => copyText(inst.instanceId, tr('inst.a99501'))}>{tr('inst.79d3ab')}</Button>
          </div>
        </div>
      ),
      actions: (
        <>
          {inst.status === 'running' ? (
            <Button size="sm" variant="outline" icon="square" onClick={() => runAction('stop')}>{tr('inst.095e93')}</Button>
          ) : (
            <Button size="sm" variant="primary" icon="play" onClick={() => runAction('start')}>{tr('inst.8e54dd')}</Button>
          )}
          <Button size="sm" variant="outline" icon="shield" onClick={openSecurity}>安全规则</Button>
          <Button size="sm" variant="outline" icon="terminal" onClick={() => { shell.closeDrawer(); openSshConfigModal(shell, inst); }}>SSH</Button>
          <Button size="sm" variant="outline" icon="monitor" onClick={() => { shell.closeDrawer(); window.dispatchEvent(new CustomEvent('oci:open-vnc', { detail: inst })); }}>VNC</Button>
        </>
      ),
    });
  }, [shell, lang]);
}

function VncConsoleModal({ inst, onClose }) {
  const { t } = useT();
  const shell = useShell();
  const [lines, setLines] = React.useState([]);
  const [state, setState] = React.useState('connecting');
  const [error, setError] = React.useState('');
  const [errorCode, setErrorCode] = React.useState('');
  const [vncUrl, setVncUrl] = React.useState('');
  const [attempt, setAttempt] = React.useState(0);
  const [installingWs, setInstallingWs] = React.useState(false);
  const [restarting, setRestarting] = React.useState(false);
  const [rfbReady, setRfbReady] = React.useState(() => !!window.OCiVnc?.RFB);
  const boxRef = React.useRef(null);
  const vncHostRef = React.useRef(null);
  const sockRef = React.useRef(null);
  const targetReady = React.useRef(false);
  const instanceId = inst.dbId ?? inst.id;
  const tenantId = inst.tenantId;
  const displayName = inst.name || 'vnc-console';

  const push = React.useCallback(line => setLines(prev => [...prev.slice(-299), line]), []);
  const fail = React.useCallback((key, message = '', code = '') => {
    setVncUrl('');
    setError(message || tr(key));
    setErrorCode(code || '');
    setState('error');
  }, []);

  React.useEffect(() => {
    if (rfbReady) return;
    const timer = setInterval(() => {
      if (window.OCiVnc?.RFB) setRfbReady(true);
    }, 200);
    return () => clearInterval(timer);
  }, [rfbReady]);

  React.useEffect(() => {
    if (instanceId == null || !String(instanceId).trim()) { fail('inst.0aab91'); return; }
    if (tenantId == null || !String(tenantId).trim()) { fail('inst.cc84e4'); return; }
    const base = (location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host;
    let ws;
    try {
      ws = new WebSocket(`${base}/ws/console`);
    } catch {
      fail('inst.78e6ea');
      return;
    }
    sockRef.current = ws;
    targetReady.current = false;
    let heartbeat;
    let opened = false;

    ws.onopen = () => {
      opened = true;
      push(tr('inst.578a8e'));
      ws.send(JSON.stringify({
        type: 'create_connection',
        data: { instanceId: String(instanceId), tenantId: String(tenantId), displayName, connectionType: 'vnc' },
      }));
      heartbeat = setInterval(() => {
        if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify({ type: 'heartbeat' }));
      }, 30000);
    };
    ws.onmessage = ({ data }) => {
      let message;
      try { message = JSON.parse(data); } catch { return; }
      switch (message?.type) {
        case 'heartbeat':
          ws.send(JSON.stringify({ type: 'heartbeat_response' }));
          break;
        case 'vnc_ready': {
          const path = message.vncUrl;
          if (typeof path !== 'string' || !/^\/ws\/vnc\?ticket=[A-Za-z0-9_-]{43}$/.test(path)) {
            fail('inst.vnc.upgrade');
            return;
          }
          targetReady.current = true;
          setError('');
          setState('connecting');
          setVncUrl(`${base}${path}`);
          break;
        }
        case 'output':
          if (typeof message.data === 'string') push(message.data);
          break;
        case 'error':
          targetReady.current = false;
          if (message.code === 'vnc_unavailable') fail('inst.vnc.unavailable', '', 'vnc_unavailable');
          else if (message.code === 'websockify_unavailable') fail('inst.3ea4de', '', 'websockify_unavailable');
          else fail('inst.73d320', message.message, message.code || '');
          break;
      }
    };
    ws.onclose = ({ reason }) => {
      clearInterval(heartbeat);
      targetReady.current = false;
      setVncUrl('');
      if (reason === 'session_expired') {
        setState('expired');
      } else if (opened) {
        fail('inst.vnc.controlClosed');
      } else {
        fail('inst.78e6ea');
        window.ociApi.request('/api/userInfo').catch(() => {});
      }
    };

    return () => {
      clearInterval(heartbeat);
      ws.onopen = ws.onmessage = ws.onclose = null;
      sockRef.current = null;
      if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify({ type: 'disconnect' }));
      ws.close();
    };
  }, [attempt, displayName, fail, instanceId, push, tenantId]);

  React.useEffect(() => {
    const element = boxRef.current;
    if (element) element.scrollTop = element.scrollHeight;
  }, [lines]);

  React.useEffect(() => {
    if (!vncUrl) return;
    const timer = setTimeout(() => fail('inst.vnc.disconnected'), 20000);
    if (!rfbReady || !vncHostRef.current) return () => clearTimeout(timer);

    let active = true;
    let socket;
    let rfb;
    try {
      socket = new WebSocket(vncUrl, ['binary']);
      rfb = new window.OCiVnc.RFB(vncHostRef.current, socket, {
        credentials: { username: 'ubuntu', password: '' },
        shared: true,
      });
      rfb.scaleViewport = true;
      rfb.resizeSession = false;
      rfb.qualityLevel = 9;
      rfb.compressionLevel = 0;
    } catch {
      clearTimeout(timer);
      socket?.close();
      fail('inst.vnc.disconnected');
      return;
    }
    rfb.addEventListener('connect', () => {
      if (!active) return;
      clearTimeout(timer);
      setState('running');
    });
    rfb.addEventListener('disconnect', () => {
      if (active) fail('inst.vnc.disconnected');
    });
    rfb.addEventListener('credentialsrequired', () => push(tr('inst.857ade')));

    return () => {
      active = false;
      clearTimeout(timer);
      rfb.disconnect();
      socket.close();
    };
  }, [fail, push, rfbReady, vncUrl]);

  const retry = () => {
    setError('');
    setErrorCode('');
    setState('connecting');
    const ws = sockRef.current;
    if (targetReady.current && ws?.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify({ type: 'refresh_vnc' }));
    } else {
      setAttempt(n => n + 1);
    }
  };

  const installWebsockify = async () => {
    if (installingWs) return;
    setInstallingWs(true);
    push('▶ 正在服务端一键安装 websockify（约 1–2 分钟）…');
    try {
      const res = await window.ociApi.request('/oci/console/websockify/install', { method: 'POST' });
      if (res?.log) push(String(res.log));
      if (res?.success) {
        push('✅ ' + (res.message || 'websockify 安装成功，正在重新连接…'));
        shell.showToast(res.message || 'websockify 安装成功', { kind: 'success' });
        retry();
      } else {
        const msg = res?.message || 'websockify 安装失败';
        push('❌ ' + msg);
        shell.showToast(msg, { kind: 'error' });
      }
    } catch (e) {
      push('❌ ' + (e?.message || e));
      shell.showToast('安装 websockify 失败：' + (e?.message || e), { kind: 'error' });
    } finally {
      setInstallingWs(false);
    }
  };

  const heavyRestart = () => {
    shell.openConfirm({
      title: '强制重启实例（重新引导）',
      body: (
        <div style={{ fontSize: 12, lineHeight: 1.7 }}>
          确定对 <b className="mono">{displayName}</b> 执行强制硬重启（<code>heavyNewRestart</code>）？
          <div style={{ marginTop: 6, color: 'var(--danger)' }}>将立即断电重置并重新引导实例，用于救援卡死或进入 VNC 引导菜单。</div>
        </div>
      ),
      danger: true,
      confirmLabel: '确认强制重启',
      onConfirm: async () => {
        setRestarting(true);
        push('▶ 正在发送强制重启指令 (heavyNewRestart)…');
        try {
          const res = await window.ociApi.request('/oci/console/heavyNewRestart', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ instanceId: String(instanceId), tenantId: String(tenantId) }),
          });
          if (res?.success) {
            push('✅ ' + (res.message || '强制重启指令已下发'));
            shell.showToast(res.message || '强制重启指令已下发', { kind: 'warn' });
          } else {
            throw new Error(res?.message || '强制重启失败');
          }
        } catch (e) {
          push('❌ ' + (e?.message || e));
          shell.showToast('强制重启失败：' + (e?.message || e), { kind: 'error' });
        } finally {
          setRestarting(false);
        }
      },
    });
  };

  const needsWebsockify = errorCode === 'websockify_unavailable' || /websockify/i.test(error || '');

  return (
    <div style={{ padding: 22 }}>
      {(state === 'error' || state === 'expired') && (
        <div role="alert" style={{ padding: '10px 12px', marginBottom: 12, background: 'var(--danger-soft)', border: '1px solid var(--danger)', borderRadius: 6, fontSize: 12, color: 'var(--danger)', display: 'flex', gap: 8, alignItems: 'center' }}>
          <Icon name="alert-circle" size={14} style={{ flexShrink: 0 }} />
          <span style={{ flex: 1 }}>{state === 'expired' ? t('inst.vnc.expired') : error}</span>
          {needsWebsockify && (
            <Button size="xs" variant="primary" icon="download" loading={installingWs} disabled={installingWs} onClick={installWebsockify}>
              {installingWs ? '安装中…' : '安装 websockify'}
            </Button>
          )}
        </div>
      )}
      {(state === 'connecting' || state === 'running') && (
        <div role="status" style={{ padding: '8px 12px', marginBottom: 12, background: 'var(--accent-soft)', border: '1px solid var(--accent)', borderRadius: 6, fontSize: 12, color: 'var(--accent)', display: 'flex', gap: 8, alignItems: 'center' }}>
          <Icon name={state === 'running' ? 'check-circle-2' : 'monitor'} size={14} />
          <span>{t(state === 'running' ? 'inst.vnc.connected' : 'inst.vnc.connecting')}</span>
        </div>
      )}
      {vncUrl && (
        <div style={{ background: 'var(--surface-code)', border: '1px solid var(--border-strong)', borderRadius: 6, overflow: 'hidden', minHeight: 320, maxHeight: 460, marginBottom: 12 }}>
          <div ref={vncHostRef} style={{ width: '100%', height: '100%', minHeight: 320 }} />
        </div>
      )}
      <div ref={boxRef} style={{
        background: 'var(--surface-code)', border: '1px solid var(--border-strong)',
        borderRadius: 6, padding: 16, fontFamily: 'var(--font-mono)', fontSize: 11.5,
        color: 'var(--success)', minHeight: vncUrl ? 120 : 160, maxHeight: 260, overflow: 'auto', lineHeight: 1.7,
      }}>
        {lines.length === 0 && <div style={{ color: 'var(--on-dark-mute)' }}>{t('inst.4eb3c3')}</div>}
        {lines.map((line, index) => <div key={index} style={{ whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{line}</div>)}
      </div>
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, marginTop: 12, justifyContent: 'space-between', alignItems: 'center' }}>
        <Button size="sm" variant="danger" icon="rotate-ccw" loading={restarting} disabled={restarting} onClick={heavyRestart}>
          强制重启 (重新引导)
        </Button>
        <div style={{ display: 'flex', gap: 8 }}>
          {state === 'error' && <Button onClick={retry}>{t('common.retry')}</Button>}
          {state === 'expired' && <Button onClick={() => window.dispatchEvent(new Event('ocip:unauthorized'))}>{t('inst.vnc.login')}</Button>}
          <Button variant="outline" onClick={onClose}>{t('inst.3fe7b5')}</Button>
        </div>
      </div>
    </div>
  );
}

function useVncModal() {
  const shell = useShell();
  return React.useCallback((inst) => {
    shell.openModal({
      title: `VNC · ${inst.name}`,
      subtitle: <span className="mono" style={{ color: 'var(--cyan)' }}>{getInstanceIp(inst)}:5900</span>,
      icon: 'monitor',
      iconColor: 'var(--cyan)',
      size: 'lg',
      body: <VncConsoleModal inst={inst} onClose={shell.closeModal} />,
      onClose: shell.closeModal,
      footer: (
        <>
          <div style={{ flex: 1 }} />
          <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.3fe7b5')}</Button>
        </>
      ),
    });
  }, [shell]);
}

// ── Real SSH terminal + SFTP ─────────────────────────────────────────────
// SshWebSocketHandler 的协议是 connect/input/resize，输出为原始文本帧。
// 这里不使用本地终端假数据；连接、输入、上传、下载全部直达后端。
function SshTerminalModal({ inst, config, onClose }) {
  const [lines, setLines] = React.useState([]);
  const [status, setStatus] = React.useState('connecting');
  const [error, setError] = React.useState('');
  const [input, setInput] = React.useState('');
  const [remotePath, setRemotePath] = React.useState('/tmp/');
  const [file, setFile] = React.useState(null);
  const [transfer, setTransfer] = React.useState('');
  const socketRef = React.useRef(null);
  const outputRef = React.useRef(null);

  const append = React.useCallback((text) => {
    if (text == null || text === '') return;
    setLines(prev => [...prev, String(text)].slice(-500));
  }, []);

  React.useEffect(() => {
    const base = (window.location.protocol === 'https:' ? 'wss://' : 'ws://') + window.location.host;
    let ws;
    try { ws = new WebSocket(`${base}/ws/ssh`); }
    catch (e) { setStatus('error'); setError(tr('inst.288089').replace('{0}',e.message || e)); return; }
    socketRef.current = ws;
    ws.onopen = () => {
      const host = config?.host || getInstanceIp(inst);
      const port = Number(config?.port || 22);
      if (!host || !config?.username) {
        setStatus('error'); setError(tr('inst.0d11d4'));
        ws.close(); return;
      }
      ws.send(JSON.stringify({ type: 'connect', data: {
        host, port, username: config.username, password: config.password || '',
      } }));
      ws.send(JSON.stringify({ type: 'resize', data: { cols: 120, rows: 32 } }));
      append(tr('inst.397a7a').replace('{0}',config.username).replace('{1}',host).replace('{2}',port));
    };
    ws.onmessage = (event) => {
      const text = String(event.data == null ? '' : event.data);
      if (/SSH conn error|IO 初始化失败|SSH WebSocket 连接失败/i.test(text)) {
        setStatus('error'); setError(text.replace(/[\r\n]+/g, ' ').trim());
      } else setStatus(current => current === 'error' ? current : 'connected');
      append(text);
    };
    ws.onerror = () => { setStatus('error'); setError(tr('inst.377227')); append(tr('inst.a785a6')); };
    ws.onclose = () => { setStatus(s => s === 'error' ? s : 'closed'); append(tr('inst.98204f')); };
    return () => { try { ws.close(); } catch {} };
  }, [append, config, inst]);

  React.useEffect(() => {
    if (outputRef.current) outputRef.current.scrollTop = outputRef.current.scrollHeight;
  }, [lines]);

  const sendInput = (value) => {
    const ws = socketRef.current;
    if (!ws || ws.readyState !== WebSocket.OPEN) {
      setError(tr('inst.edfb58'));
      setStatus('error');
      return;
    }
    ws.send(JSON.stringify({ type: 'input', data: value }));
  };

  const upload = async () => {
    if (!file) { setError(tr('inst.68ea13')); return; }
    setTransfer('uploading'); setError('');
    try {
      const result = await window.ociServices.instance.sftpUpload({
        host: config.host || getInstanceIp(inst), port: Number(config.port || 22),
        username: config.username, password: config.password || '', remotePath, file,
      });
      if (!result?.success) throw new Error(result?.message || tr('inst.54e5de'));
      append(`✓ ${result.message || tr('inst.uploadOk')}`);
    } catch (e) { setError(tr('inst.f183d4').replace('{0}',e.message || e)); }
    finally { setTransfer(''); }
  };

  const download = async () => {
    if (!remotePath.trim()) { setError(tr('inst.2f318b')); return; }
    setTransfer('downloading'); setError('');
    try {
      const response = await window.ociServices.instance.sftpDownloadResponse({
        host: config.host || getInstanceIp(inst), port: Number(config.port || 22),
        username: config.username, password: config.password || '', remotePath: remotePath.trim(),
      });
      const disposition = response?.headers?.get?.('Content-Disposition') || '';
      const match = disposition.match(/filename\*?=(?:UTF-8'')?["']?([^"';\r\n]+)/i);
      const serverName = match ? decodeURIComponent(match[1]) : '';
      const blob = await response.blob();
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url; a.download = serverName || remotePath.trim().split('/').pop() || 'download';
      document.body.appendChild(a); a.click(); a.remove(); URL.revokeObjectURL(url);
      append(tr('inst.85c304').replace('{0}',remotePath.trim()));
    } catch (e) { setError(tr('inst.2459fd').replace('{0}',e.message || e)); }
    finally { setTransfer(''); }
  };

  return (
    <div style={{ padding: 20 }}>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10, fontSize: 12 }}>
        <span className="mono">{config.username}@{config.host || getInstanceIp(inst)}:{config.port || 22}</span>
        <span style={{ color: status === 'connected' ? 'var(--accent)' : status === 'error' ? 'var(--danger)' : 'var(--fg-2)' }}>
          {status === 'connected' ? tr('inst.c5ea9c') : status === 'error' ? tr('inst.d52359') : status === 'closed' ? tr('inst.3842ba') : tr('inst.5e8eb2')}
        </span>
      </div>
      {error && <div style={{ padding: '8px 10px', marginBottom: 10, color: 'var(--danger)', background: 'var(--danger-soft)', border: '1px solid var(--danger)', borderRadius: 5, fontSize: 11.5 }}>{error}</div>}
      <div ref={outputRef} style={{ height: 300, overflow: 'auto', padding: 12, background: 'var(--surface-code)', border: '1px solid var(--border-strong)', borderRadius: 6, color: 'var(--success)', fontFamily: 'var(--font-mono)', fontSize: 11.5, whiteSpace: 'pre-wrap', lineHeight: 1.55 }}>
        {lines.length ? lines.join('') : tr('inst.d32d7a')}
      </div>
      <div style={{ display: 'flex', gap: 6, marginTop: 8 }}>
        <input value={input} disabled={status !== 'connected'} onChange={e => setInput(e.target.value)} onKeyDown={e => { if (e.key === 'Enter') { sendInput(`${input}\n`); setInput(''); } }} placeholder={tr('inst.d863c8')} style={{ flex: 1, padding: '8px 10px', background: 'var(--bg-2)', border: '1px solid var(--border)', borderRadius: 5, color: 'var(--fg-0)', fontFamily: 'var(--font-mono)' }} />
        <Button size="sm" variant="primary" disabled={status !== 'connected' || !input} onClick={() => { sendInput(input); setInput(''); }}>{tr('inst.1535fc')}</Button>
      </div>
      <div style={{ display: 'flex', gap: 6, alignItems: 'center', marginTop: 12 }}>
        <TextInput value={remotePath} onChange={setRemotePath} mono placeholder={tr('inst.d8ed13')} />
        <input type="file" onChange={e => setFile(e.target.files?.[0] || null)} style={{ maxWidth: 180, color: 'var(--fg-2)', fontSize: 11 }} />
        <Button size="sm" variant="outline" loading={transfer === 'uploading'} disabled={status !== 'connected' || transfer === 'uploading'} onClick={upload}>{tr('inst.d5a73b')}</Button>
        <Button size="sm" variant="outline" loading={transfer === 'downloading'} disabled={status !== 'connected' || transfer === 'downloading'} onClick={download}>{tr('inst.f26ef9')}</Button>
      </div>
      <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 12 }}><Button variant="ghost" size="md" onClick={onClose}>{tr('inst.3fe7b5')}</Button></div>
    </div>
  );
}

function openSshTerminalModal(shell, inst, config) {
  shell.openModal({
    title: tr('inst.22cceb').replace('{0}',inst.name),
    subtitle: <span className="mono">{config.username}@{config.host || getInstanceIp(inst)}:{config.port || 22}</span>,
    icon: 'terminal', iconColor: 'var(--accent)', size: 'lg',
    body: <SshTerminalModal inst={inst} config={config} onClose={shell.closeModal} />,
    onClose: shell.closeModal,
  });
}

function openSshConfigModal(shell, inst) {
  const ConfigBody = () => {
    const [cfg, setCfg] = React.useState({ username: 'ubuntu', port: '22', password: '' });
    const [loading, setLoading] = React.useState(true);
    const [saving, setSaving] = React.useState(false);
    const [error, setError] = React.useState('');
    React.useEffect(() => {
      window.ociServices.instance.getSshConfig({ instanceId: String(inst.dbId ?? inst.id) })
        .then(j => {
          if (!j?.success) throw new Error(j?.message || tr('inst.a8f036'));
          if (!j.data) {
            // 首次连接时后端没有 CloudSshConn；保留诊断信息但仍展示
            // 可编辑表单，让用户能够录入并保存真实 SSH 凭据。
            setError(j.message || tr('inst.590fdf'));
            return;
          }
          setCfg({ username: j.data.username || 'ubuntu', port: String(j.data.port || 22), password: j.data.sshPassword || '', host: j.data.host || getInstanceIp(inst) });
        })
        .catch(e => setError(tr('inst.6e8dad').replace('{0}',e.message || e)))
        .finally(() => setLoading(false));
    }, []);
    if (loading) return <div style={{ padding: 24, color: 'var(--fg-2)' }}>{tr('inst.21b06c')}</div>;
    return <div style={{ padding: 20 }}>
      {error && <div style={{ color: 'var(--danger)', background: 'var(--danger-soft)', border: '1px solid var(--danger)', borderRadius: 6, padding: 10, marginBottom: 12, fontSize: 12 }}>{error}</div>}
      <FormRow label={tr('inst.652273')}><span className="mono">{cfg.host || getInstanceIp(inst) || tr('inst.0e3de5')}</span></FormRow>
      <FormRow label={tr('inst.819767')} required><TextInput value={cfg.username} onChange={v => setCfg({ ...cfg, username: v })} mono /></FormRow>
      <FormRow label={tr('inst.c76cfe')} required><NumberInput value={Number(cfg.port)} onChange={v => setCfg({ ...cfg, port: String(v) })} min={1} max={65535} /></FormRow>
      <FormRow label={tr('inst.a81052')} required hint={tr('inst.7c4826')}><TextInput value={cfg.password} onChange={v => setCfg({ ...cfg, password: v })} type="password" mono /></FormRow>
      <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 12 }}>
        <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.625fb2')}</Button>
        <Button variant="outline" size="md" icon="terminal" disabled={!cfg.username.trim() || !cfg.password || !(cfg.host || getInstanceIp(inst))} onClick={() => { shell.closeModal(); openSshTerminalModal(shell, inst, cfg); }}>{tr('inst.e0f0e4')}</Button>
        <Button variant="primary" size="md" loading={saving} disabled={saving || !cfg.username.trim() || !cfg.password} onClick={async () => {
          setSaving(true);
          try {
            const j = await window.ociServices.instance.saveSshConfig({ instanceId: String(inst.dbId ?? inst.id), username: cfg.username, port: cfg.port, password: cfg.password });
            if (!j?.success) throw new Error(j?.message || tr('inst.092aaf'));
            shell.closeModal(); shell.showToast(tr('inst.a28612'), { kind: 'success' });
          } catch (e) { shell.showToast(tr('inst.2c9309').replace('{0}',e.message || e), { kind: 'error' }); }
          finally { setSaving(false); }
        }}>{tr('inst.be5fbb')}</Button>
      </div>
    </div>;
  };
  shell.openModal({ title: tr('inst.8c0f0f').replace('{0}',inst.name), icon: 'terminal', iconColor: 'var(--cyan)', size: 'md', body: <ConfigBody /> });
}

function useReinstallModal() {
  const shell = useShell();
  return React.useCallback((inst) => {
    const state = { os: 'ubuntu-22.04', cloudInit: 'none', keepData: false };
    const render = () => {
      shell.openDrawer({
        title: tr('inst.0dab1f').replace('{0}',inst.name),
        subtitle: tr('inst.88057b'),
        icon: 'refresh-cw',
        iconColor: 'var(--orange)',
        width: 560,
        bodyPadding: 0,
        body: (
          <div style={{ padding: 22 }}>
            <div style={{
              padding: 10, background: 'var(--danger-soft)', border: '1px solid var(--danger)',
              borderRadius: 6, marginBottom: 14, fontSize: 11.5, color: 'var(--fg-1)',
              display: 'flex', gap: 8, alignItems: 'flex-start',
            }}>
              <Icon name="alert-triangle" size={13} style={{ color: 'var(--danger)', marginTop: 2 }} />
              <div><b style={{ color: 'var(--danger)' }}>{tr('inst.829281')}</b> {tr('inst.989bd4')}</div>
            </div>

            <FormRow label={tr('inst.a0e88e')} required>
              <CheckboxGroup
                value={[state.os]}
                onChange={v => { state.os = v[v.length - 1] || state.os; render(); }}
                columns={2}
                options={[
                  { value: 'ubuntu-22.04', label: 'Ubuntu 22.04 LTS' },
                  { value: 'ubuntu-24.04', label: 'Ubuntu 24.04 LTS' },
                  { value: 'oracle-linux-9', label: 'Oracle Linux 9' },
                  { value: 'debian-12', label: 'Debian 12' },
                  { value: 'rocky-9', label: 'Rocky Linux 9' },
                  { value: 'alma-9', label: 'AlmaLinux 9' },
                ]}
              />
            </FormRow>

            <FormRow label={tr('inst.48d067')}>
              <CustomDropdown value={state.cloudInit} onChange={e => { state.cloudInit = e; render(); }} height={32} width="100%">
                <option value="none">{tr('inst.57ed11')}</option>
                <option value="docker-bbr">docker + bbr</option>
                <option value="k3s">{tr('inst.f5f734')}</option>
                <option value="xray-reality">Xray + Reality</option>
              </CustomDropdown>
            </FormRow>

            <div style={{ padding: 12, background: 'var(--bg-2)', border: '1px solid var(--border)', borderRadius: 6, marginTop: 4, fontSize: 11.5 }}>
              <b style={{ color: 'var(--fg-0)' }}>{tr('inst.2e4a64')}</b>
              <ul style={{ margin: '4px 0 0 0', paddingLeft: 16, color: 'var(--fg-2)' }}>
                <li>{tr('inst.0a77f5')} <span className="mono" style={{ color: 'var(--cyan)' }}>{getInstanceIp(inst)}</span></li>
                <li>{tr('inst.cb642e')}</li>
                <li>{tr('inst.87cc8a')}</li>
              </ul>
            </div>
          </div>
        ),
        footer: (
          <>
            <Button variant="ghost" size="md" onClick={shell.closeDrawer}>{tr('inst.625fb2')}</Button>
            <Button variant="danger" size="md" icon="refresh-cw" onClick={() => {
              shell.closeDrawer();
              shell.openConfirm({
                title: tr('inst.df0204').replace('{0}',inst.name),
                body: <div>{tr('inst.a1f3b2')}<br/>{tr('inst.1fa2e6')} <b>{state.os}</b></div>,
                danger: true,
                requireText: inst.name,
                confirmLabel: tr('inst.542e15'),
                onConfirm: async () => {
                  try {
                    const j = await window.ociServices.instance.quickDD2({ instanceId: String(inst.dbId ?? inst.id), osType: state.osType || state.os || 'Ubuntu', osVersion: state.osVersion || '', ddPassword: state.ddPassword || '' });
                    if (j?.success) { shell.showToast(tr('inst.3457d3').replace('{0}',inst.name).replace('{1}',state.os), { kind: 'warn' }); window.dispatchEvent(new CustomEvent('oci:instances-changed')); }
                    else shell.showToast(tr('inst.ffdbec').replace('{0}',(j && j.message) || ''), { kind: 'error' });
                  } catch (e) { shell.showToast(tr('inst.ffdbec').replace('{0}',e.message || e), { kind: 'error' }); }
                },
              });
            }}>{tr('inst.38ce27')}</Button>
          </>
        ),
      });
    };
    render();
  }, [shell]);
}

function useSnapshotModal() {
  const shell = useShell();
  return React.useCallback((inst) => {
    const state = { name: `${inst.name}-${new Date().toISOString().slice(0, 10)}`, description: '', freezeFs: true };
    const render = () => {
      shell.openDrawer({
        title: tr('inst.5196be').replace('{0}',inst.name),
        subtitle: tr('inst.ad3da0'),
        icon: 'camera',
        iconColor: 'var(--info)',
        width: 560,
        bodyPadding: 0,
        body: (
          <div style={{ padding: 22 }}>
            <FormRow label={tr('inst.b67cbf')} required>
              <TextInput mono value={state.name} onChange={v => { state.name = v; render(); }} />
            </FormRow>
            <FormRow label={tr('inst.26420e')}>
              <TextArea value={state.description} onChange={v => { state.description = v; render(); }} rows={2} placeholder={tr('inst.c3cd7c')} />
            </FormRow>
            <label style={{
              padding: '9px 12px', background: 'var(--bg-2)', border: '1px solid var(--border)',
              borderRadius: 6, display: 'flex', alignItems: 'center', gap: 10, fontSize: 12, cursor: 'pointer',
            }}>
              <ToggleSwitch value={state.freezeFs} onChange={v => { state.freezeFs = v; render(); }} />
              <span style={{ flex: 1, color: 'var(--fg-0)' }}>{tr('inst.e5e2c2')}</span>
              <span style={{ fontSize: 10, color: 'var(--fg-3)' }}>{tr('inst.9a91dd')}</span>
            </label>
          </div>
        ),
        footer: (
          <>
            <Button variant="ghost" size="md" onClick={shell.closeDrawer}>{tr('inst.625fb2')}</Button>
            <Button variant="primary" size="md" icon="camera" onClick={async () => {
              try {
                const j = await window.ociServices.instance.sysImageBackUp({ instanceId: String(inst.dbId ?? inst.id), tenantId: String(inst.tenantId ?? ''), compartmentId: inst.compartmentId || '' });
                // /oci/sysImageBackUp 成功时返回空 200；只有明确的错误
                // 状态或 success=false 才算失败。
                if (!j || (j.status !== 'error' && j.success !== false)) {
                  shell.showToast(tr('inst.f6e8b8').replace('{0}',state.name), { kind: 'success' });
                  window.dispatchEvent(new CustomEvent('oci:instances-changed'));
                  shell.closeDrawer();
                } else {
                  shell.showToast(tr('inst.ad4401').replace('{0}',j.message || j.error || tr('inst.unknown')), { kind: 'error' });
                }
              } catch (e) { shell.showToast(tr('inst.ad4401').replace('{0}',e.message || e), { kind: 'error' }); }
            }}>{tr('inst.d9ac92')}</Button>
          </>
        ),
      });
    };
    render();
  }, [shell]);
}

// ─── 16 项 · 实例行操作(2 列浮动菜单) ──────────────────────
// 对齐原项目"实例管理"表格行的操作集合;由 tenant-resources 等页面调用
// - 使用 portal 挂到 document.body,避免被父级 transform 上下文影响
// - 定位:菜单右边缘对齐按钮右边缘,紧贴按钮下方;下方空间不足则向上翻转
// - 危险动作(终止/删除)显示红色;成功/信息动作显示对应主题色
function InstanceRowActionMenu({ inst, anchorEl, onClose, onAction }) {
  // 按原项目 doubleDimple/oci-start 的 oci_machine_list.ftl dropdown-panel 严格对齐:
  // - state === 'stopped' → 显示"启动实例";state === 'running' → 显示"停止实例"
  //   其他后端状态不添加启停动作，保持与原项目条件分支一致。
  // - ipv6 === 'enabled'  → 显示 "复制IPv6" + "管理IPv6" (2 项)
  //   否则              → 显示 "启用IPv6" (1 项 · 引导用户购买/分配 IPv6)
  // - 终止/删除记录 用 danger 色;其它标为主题色以区分组
  const isRunning = inst?.status === 'running';
  const isStopped = inst?.status === 'stopped';
  const hasIpv6   = inst?.ipv6 === 'enabled';

  const items = [];
  if (isStopped) {
    items.push({ id: 'start', label: tr('inst.a4d877'), icon: 'play',   color: 'var(--accent)' });
  } else if (isRunning) {
    items.push({ id: 'stop',  label: tr('inst.1e1f9b'), icon: 'square', color: 'var(--orange)' });
  }
  items.push({ id: 'terminate', label: tr('inst.8d33c6'), icon: 'x-square', color: 'var(--danger)' });
  items.push({ id: 'edit-note', label: tr('inst.b1bfe2'), icon: 'edit-3' });
  items.push({ id: 'edit-name', label: tr('inst.797426'), icon: 'tag' });
  items.push({ id: 'edit-shape', label: tr('inst.2e4b9b'), icon: 'cpu' });
  items.push({ id: 'edit-disk',  label: tr('inst.64694d'), icon: 'hard-drive' });
  // 原项目提供 VPU 调整入口；当前后端没有对应 Controller，保留入口并在弹窗中明确提示未执行。
  items.push({ id: 'edit-vpu',   label: tr('inst.0777f6'), icon: 'sliders', color: 'var(--fg-3)' });
  items.push({ id: 'copy-ipv4',   label: tr('inst.6ed0d0'), icon: 'copy',       color: 'var(--info)' });
  items.push({ id: 'switch-ipv4', label: tr('inst.428d82'), icon: 'refresh-cw' });
  if (hasIpv6) {
    items.push({ id: 'copy-ipv6',   label: tr('inst.fa6732'), icon: 'copy',  color: 'var(--info)' });
    items.push({ id: 'manage-ipv6', label: tr('inst.5bb7a3'), icon: 'globe' });
  } else {
    items.push({ id: 'enable-ipv6', label: tr('inst.af776f'), icon: 'plus-circle', color: 'var(--accent)' });
  }
  items.push({ id: 'ssh',     label: tr('inst.b4399d'), icon: 'terminal', color: 'var(--accent)' });
  items.push({ id: 'run-command', label: tr('rc.actionBtn'), icon: 'play-circle', color: 'var(--cyan)' });
  items.push({ id: 'vnc',     label: tr('inst.7d20ca'), icon: 'monitor' });
  items.push({ id: 'network', label: tr('inst.2f6dbb'), icon: 'share-2' });
  items.push({ id: 'security', label: '安全规则', icon: 'shield', color: 'var(--info)' });
  items.push({ id: 'reinstall',  label: tr('inst.d797c4'), icon: 'rotate-ccw', color: 'var(--orange)' });
  items.push({ id: 'delete-rec', label: tr('inst.a79020'), icon: 'trash-2',    color: 'var(--danger)' });

  const header = (
    <>
      <StatusDot status={inst?.status || 'idle'} size={5} pulse={isRunning} />
      <span className="mono" style={{
        color: 'var(--fg-0)', fontWeight: 500,
        overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap',
        flex: 1, minWidth: 0,
      }}>{inst?.name || tr('inst.480c21')}</span>
      <span style={{ fontSize: 9.5, color: 'var(--fg-3)', textTransform: 'uppercase', letterSpacing: 0.5 }}>
        {items.length} {tr('inst.29645b')}
      </span>
    </>
  );

  return (
    <RowActionMenu
      anchorEl={anchorEl}
      header={header}
      items={items}
      onClose={onClose}
      onAction={(id) => onAction(id, inst)}
    />
  );
}

// 通用的 dispatch(接受 shell + inst + tenant 上下文,返回 (actionId) => void)
function makeInstanceActionRunner(shell, inst, tenant) {
  const svc = window.ociServices && window.ociServices.instance;
  const dbId = String(inst.dbId ?? inst.id ?? '');
  const ociId = String(inst.instanceId ?? '');
  const refreshInstances = () => {
    try { window.dispatchEvent(new CustomEvent('oci:instances-changed')); } catch {}
  };
  const responseSucceeded = (payload) => payload && (payload.success === true || payload.status === 'success');
  const runMutation = async (request, successMessage, failureLabel) => {
    try {
      const payload = await request();
      if (!responseSucceeded(payload)) throw new Error(payload?.message || tr('inst.d33183').replace('{0}',failureLabel));
      shell.showToast(successMessage, { kind: 'success' });
      refreshInstances();
      return payload;
    } catch (e) {
      shell.showToast(`${failureLabel}: ${e.message || e}`, { kind: 'error' });
      return null;
    }
  };
  const copyToClipboard = async (text, label) => {
    try {
      await navigator.clipboard.writeText(text);
      shell.showToast(tr('inst.4e74a2').replace('{0}',label).replace('{1}',text), { kind: 'success' });
    } catch {
      shell.showToast(tr('inst.039b03').replace('{0}',text), { kind: 'warn' });
    }
  };
  return (actionId) => {
    switch (actionId) {
      case 'stop':
        shell.openConfirm({
          title: tr('inst.27fe8c'),
          body: <div>{tr('inst.7a2207')} <b className="mono">{inst.name}</b>?<div style={{ marginTop: 6, color: 'var(--fg-3)' }}>{tr('inst.4e4368')}</div></div>,
          confirmLabel: tr('inst.1e1f9b'),
          onConfirm: async () => {
            await runMutation(() => svc.stop({ instanceId: dbId }), tr('inst.8136aa').replace('{0}',inst.name), tr('inst.095e93'));
          },
        });
        return;
      case 'start':
        shell.openConfirm({
          title: tr('inst.27fe8c'),
          body: <div>{tr('inst.813a7c')} <b className="mono">{inst.name}</b>?</div>,
          confirmLabel: tr('inst.a4d877'),
          onConfirm: async () => {
            await runMutation(() => svc.start({ instanceId: dbId }), tr('inst.f90a9c').replace('{0}',inst.name), tr('inst.8e54dd'));
          },
        });
        return;
      case 'terminate':
        openTerminateInstanceModal(shell, inst);
        return;
      case 'edit-note':
        openUpdateRemarkModal(shell, inst);
        return;
      case 'edit-name':
        openUpdateNameModal(shell, inst);
        return;
      case 'edit-shape':
        openUpdateConfigModal(shell, inst);
        return;
      case 'edit-disk':
        openUpdateBootVolumeModal(shell, inst);
        return;
      case 'edit-vpu':
        openUpdateVpuModal(shell, inst);
        return;
      case 'copy-ipv4':
        return copyToClipboard(getInstanceIp(inst) || tr('inst.0e3de5'), 'IPv4');
      case 'switch-ipv4':
        openChangeIpModal(shell, inst);
        return;
      case 'copy-ipv6':
        return copyToClipboard(
          Array.isArray(inst.ipv6Addresses) ? inst.ipv6Addresses.join(', ') : (inst.ipv6Addresses || tr('inst.463776')),
          'IPv6',
        );
      case 'manage-ipv6':
        openManageIpv6Modal(shell, inst);
        return;
      case 'enable-ipv6':
        openManageIpv6Modal(shell, inst, { mode: 'enable' });
        return;
      case 'ssh':
        try { window.dispatchEvent(new CustomEvent('oci:open-ssh', { detail: inst })); } catch {}
        return;
      case 'run-command':
        if (window.openRunCommandModal) window.openRunCommandModal(shell, inst);
        return;
      case 'vnc':
        try { window.dispatchEvent(new CustomEvent('oci:open-vnc', { detail: inst })); } catch {}
        return;
      case 'network':
        openNetworkManageModal(shell, inst);
        return;
      case 'security': {
        const tenantId = inst.tenantId || tenant?.id || tenant?.tenantId;
        if (!tenantId) {
          shell.showToast('缺少租户 ID，无法打开安全规则', { kind: 'warn' });
          return;
        }
        const tenantObj = tenant || { id: tenantId, tenantId, name: inst.tenantName || inst.tenancyName || '', region: inst.region || '' };
        if (typeof showSecurityModal === 'function') {
          showSecurityModal(shell, tenantObj, tenantObj);
        } else {
          shell.showToast('安全规则模块未就绪', { kind: 'warn' });
        }
        return;
      }
      case 'reinstall':
        openQuickDDModal(shell, inst);
        return;
      case 'delete-rec':
        shell.openConfirm({
          title: tr('inst.6a88be').replace('{0}',inst.name),
          body: (
            <div>
              {tr('inst.6977f9')}<b>{tr('inst.c38f75')}</b>{tr('inst.0a674b')}
              <div style={{ marginTop: 6, color: 'var(--fg-3)' }}>{tr('inst.f0ab8c')}</div>
            </div>
          ),
          confirmLabel: tr('inst.a79020'),
          onConfirm: async () => {
            await runMutation(() => svc.deleteRecord({ id: dbId }), tr('inst.17b860'), tr('inst.2f4aad'));
          },
        });
        return;
      default:
        shell.showToast(tr('inst.93dbe7').replace('{0}',actionId), { kind: 'warn' });
    }
  };
}

// ═══════════════════════════════════════════════════════════════════════
// 实例操作 · 表单弹窗(严格对齐原项目 oci_machine_list.ftl 里的 modal 结构)
// ═══════════════════════════════════════════════════════════════════════

// #1 修改备注 — machine.updateRemark / machine.content
function openUpdateRemarkModal(shell, inst) {
  const RemarkBody = () => {
    const [val, setVal] = React.useState(inst.remark || '');
    const [saving, setSaving] = React.useState(false);
    return (
      <div style={{ padding: 20 }}>
        <FormRow label={tr('inst.2f4c8b')}>
          <TextArea
            value={val}
            onChange={setVal}
            placeholder={tr('inst.b351a1')}
            rows={4}
          />
        </FormRow>
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 8 }}>
          <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.625fb2')}</Button>
          <Button variant="primary" size="md" icon="check" loading={saving} disabled={saving} onClick={async () => {
            if (saving) return;
            setSaving(true);
            shell.showToast(tr('inst.2f7a3c'), { kind: 'info' });
            try {
              const j = await window.ociServices.instance.updateRemark({ instanceId: String(inst.dbId ?? inst.id), remark: val });
              if (!j?.success) throw new Error(j?.message || tr('inst.e6da38'));
              shell.closeModal();
              shell.showToast(tr('inst.22077c').replace('{0}',inst.name), { kind: 'success' });
              window.dispatchEvent(new CustomEvent('oci:instances-changed'));
            } catch (e) {
              shell.showToast(tr('inst.b6dcea').replace('{0}',e.message || e), { kind: 'error' });
            } finally { setSaving(false); }
          }}>{tr('inst.e83a25')}</Button>
        </div>
      </div>
    );
  };
  shell.openModal({
    title: tr('inst.b1bfe2'),
    subtitle: <span className="mono">{inst.name}</span>,
    icon: 'edit-3', iconColor: 'var(--fg-1)',
    size: 'md',
    body: <RemarkBody />,
  });
}

// #2 编辑名称 — machine.updateName / machine.newName
function openUpdateNameModal(shell, inst) {
  const NameBody = () => {
    const [val, setVal] = React.useState(inst.name || '');
    const [saving, setSaving] = React.useState(false);
    return (
      <div style={{ padding: 20 }}>
        <FormRow label={tr('inst.352de2')} hint={tr('inst.0b7464')} required>
          <TextInput
            value={val}
            onChange={setVal}
            placeholder={tr('inst.adf94c')}
            mono
          />
        </FormRow>
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 8 }}>
          <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.625fb2')}</Button>
          <Button variant="primary" size="md" icon="check" loading={saving} disabled={saving} onClick={async () => {
            if (saving) return;
            if (!val.trim()) { shell.showToast(tr('inst.adf94c'), { kind: 'warn' }); return; }
            setSaving(true);
            shell.showToast(tr('inst.e90209'), { kind: 'info' });
            try {
              const j = await window.ociServices.instance.updateName({ instanceId: String(inst.dbId ?? inst.id), newName: val.trim() });
              if (!j?.success) throw new Error(j?.message || tr('inst.f75ada'));
              shell.closeModal();
              shell.showToast(tr('inst.1d4f65').replace('{0}',val.trim()), { kind: 'success' });
              window.dispatchEvent(new CustomEvent('oci:instances-changed'));
            } catch (e) {
              shell.showToast(tr('inst.8f816e').replace('{0}',e.message || e), { kind: 'error' });
            } finally { setSaving(false); }
          }}>{tr('inst.e83a25')}</Button>
        </div>
      </div>
    );
  };
  shell.openModal({
    title: tr('inst.797426'),
    subtitle: <span className="mono">{inst.name}</span>,
    icon: 'tag', iconColor: 'var(--fg-1)',
    size: 'md',
    body: <NameBody />,
  });
}

// #3 修改配置 — machine.update / cpuInput + memoryInput
function openUpdateConfigModal(shell, inst) {
  const ConfigBody = () => {
    const [cpu, setCpu] = React.useState(getInstanceCpu(inst) || 1);
    const [mem, setMem] = React.useState(getInstanceMem(inst) || 6);
    const [saving, setSaving] = React.useState(false);
    return (
      <div style={{ padding: 20 }}>
        <FormRow label="CPU (OCPU)" hint="1 - 24">
          <NumberInput value={cpu} onChange={setCpu} min={1} max={24} />
        </FormRow>
        <FormRow label={tr('inst.02d4e1')} hint="1 - 256">
          <NumberInput value={mem} onChange={setMem} min={1} max={256} />
        </FormRow>
        <div style={{
          padding: '10px 12px',
          background: 'var(--info-soft)',
          border: '1px solid var(--info)',
          borderRadius: 'var(--radius-sm)',
          fontSize: 11.5, color: 'var(--info)',
          marginBottom: 12,
        }}>
          <Icon name="info" size={12} style={{ marginRight: 6, verticalAlign: 'middle' }} />
          {tr('inst.9a1bdc')}<b>{tr('inst.829778')}</b>{tr('inst.fbc14f')} <b>{getInstanceCpu(inst)}C / {getInstanceMem(inst)}G</b>
        </div>
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.625fb2')}</Button>
          <Button variant="primary" size="md" icon="check" loading={saving} disabled={saving} onClick={async () => {
            if (saving) return;
            setSaving(true);
            shell.showToast(tr('inst.20053c'), { kind: 'info' });
            try {
              const j = await window.ociServices.instance.updateConfig({ instanceId: String(inst.dbId ?? inst.id), cpu: Number(cpu), memory: Number(mem) });
              if (!j?.success) throw new Error(j?.message || tr('inst.742625'));
              shell.closeModal();
              shell.showToast(tr('inst.9d7efc').replace('{0}',cpu).replace('{1}',mem), { kind: 'success' });
              window.dispatchEvent(new CustomEvent('oci:instances-changed'));
            } catch (e) {
              shell.showToast(tr('inst.c9b015').replace('{0}',e.message || e), { kind: 'error' });
            } finally { setSaving(false); }
          }}>{tr('inst.e83a25')}</Button>
        </div>
      </div>
    );
  };
  shell.openModal({
    title: tr('inst.f32fff'),
    subtitle: <span className="mono">{inst.name}</span>,
    icon: 'cpu', iconColor: 'var(--info)',
    size: 'md',
    body: <ConfigBody />,
  });
}

// #4 调整磁盘 — machine.updateDiskSize / machine.vsize / bootVolumeSizeInput (min 47)
function openUpdateBootVolumeModal(shell, inst) {
  const DiskBody = () => {
    const [size, setSize] = React.useState(inst.disk || 50);
    const [saving, setSaving] = React.useState(false);
    return (
      <div style={{ padding: 20 }}>
        <FormRow label={tr('inst.13c005')} hint={tr('inst.46b295').replace('{0}',inst.disk)} required>
          <NumberInput value={size} onChange={setSize} min={47} max={32768} />
        </FormRow>
        <div style={{
          padding: '10px 12px',
          background: 'var(--orange-soft)',
          border: '1px solid var(--orange)',
          borderRadius: 'var(--radius-sm)',
          fontSize: 11.5, color: 'var(--orange)',
          marginBottom: 12,
        }}>
          <Icon name="alert-triangle" size={12} style={{ marginRight: 6, verticalAlign: 'middle' }} />
          <b>{tr('inst.9d636b')}</b>{tr('inst.094191')} <span className="mono">oci-growfs</span> {tr('inst.e8c265')}
        </div>
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.625fb2')}</Button>
          <Button variant="primary" size="md" icon="check" loading={saving} disabled={saving || Number(size) === Number(inst.disk)} onClick={async () => {
            if (saving) return;
            if (size < 47) { shell.showToast(tr('inst.0a17cb'), { kind: 'warn' }); return; }
            setSaving(true);
            shell.showToast(tr('inst.0c6512'), { kind: 'info' });
            try {
              const j = await window.ociServices.instance.updateBootVolume({ instanceId: String(inst.dbId ?? inst.id), bootVolumeSize: Number(size), expand: Number(size) >= Number(inst.disk) });
              if (!j?.success) throw new Error(j?.message || tr('inst.90ef5d'));
              shell.closeModal();
              shell.showToast(tr('inst.fb52aa').replace('{0}',size), { kind: 'success' });
              window.dispatchEvent(new CustomEvent('oci:instances-changed'));
            } catch (e) {
              shell.showToast(tr('inst.7aa9cb').replace('{0}',e.message || e), { kind: 'error' });
            } finally { setSaving(false); }
          }}>{tr('inst.e83a25')}</Button>
        </div>
      </div>
    );
  };
  shell.openModal({
    title: tr('inst.64694d'),
    subtitle: <span className="mono">{inst.name}</span>,
    icon: 'hard-drive', iconColor: 'var(--info)',
    size: 'md',
    body: <DiskBody />,
  });
}

// #5 调整 VPU — PUT /tenants/update-volumes/{bootVolumeId}
function openUpdateVpuModal(shell, inst) {
  const VpuBody = () => {
    // 原项目 `${instance.vpusPerGB!0}` 缺失时显示 0，必须保留合法的 0 值。
    const [vpu, setVpu] = React.useState(inst.vpu == null || inst.vpu === '' ? 0 : Number(inst.vpu));
    const [saving, setSaving] = React.useState(false);
    return (
      <div style={{ padding: 20 }}>
        <FormRow label={tr('inst.a8b957').replace('{0}',vpu)} hint={tr('inst.d0eed1')}>
          <input
            type="range"
            min={0} max={120} step={10}
            value={vpu}
            onChange={e => setVpu(+e.target.value)}
            style={{ width: '100%', accentColor: 'var(--accent)' }}
          />
          <div style={{
            display: 'flex', justifyContent: 'space-between',
            fontSize: 10, color: 'var(--fg-3)', marginTop: 4,
            fontFamily: 'var(--font-mono)',
          }}>
            {[0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120].map(n => <span key={n}>{n}</span>)}
          </div>
        </FormRow>
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.625fb2')}</Button>
          <Button variant="primary" size="md" icon="check" loading={saving} disabled={saving} onClick={async () => {
            if (saving) return;
            if (!inst.bootVolumeId) {
              shell.showToast(tr('inst.b76f89'), { kind: 'error' });
              return;
            }
            setSaving(true);
            shell.showToast(tr('inst.67c349'), { kind: 'info' });
            try {
              const j = await window.ociServices.instance.updateVpu({
                bootVolumeId: String(inst.bootVolumeId),
                tenantId: String(inst.tenantId ?? ''),
                vpusPerGB: vpu,
                instanceDetailId: inst.dbId ?? inst.id,
              });
              if (!j?.success) throw new Error(j?.message || tr('inst.6e2b5c'));
              shell.closeModal();
              shell.showToast(j.message || tr('inst.7f7560').replace('{0}',inst.name).replace('{1}',vpu), { kind: 'success' });
              window.dispatchEvent(new CustomEvent('oci:instances-changed'));
            } catch (e) {
              shell.showToast(tr('inst.d15cc5').replace('{0}',e.message || e), { kind: 'error' });
            } finally { setSaving(false); }
          }}>{tr('inst.e83a25')}</Button>
        </div>
      </div>
    );
  };
  shell.openModal({
    title: tr('inst.26685a'),
    subtitle: <span className="mono">{inst.name}</span>,
    icon: 'sliders', iconColor: 'var(--info)',
    size: 'md',
    body: <VpuBody />,
  });
}

// #6 切换 IPv4 — machine.changeIp / 支持多个 CIDR
function openChangeIpModal(shell, inst) {
  const IpBody = () => {
    const [cidrs, setCidrs] = React.useState(['']);
    const [saving, setSaving] = React.useState(false);
    const [result, setResult] = React.useState(null);
    const addCidr = () => setCidrs([...cidrs, '']);
    const removeCidr = (i) => setCidrs(cidrs.filter((_, idx) => idx !== i));
    const updateCidr = (i, v) => setCidrs(cidrs.map((c, idx) => idx === i ? v : c));
    return (
      <div style={{ padding: 20 }}>
        <div style={{
          padding: '10px 12px',
          background: 'var(--info-soft)',
          border: '1px solid var(--info)',
          borderRadius: 'var(--radius-sm)',
          fontSize: 11.5, color: 'var(--info)',
          marginBottom: 14,
        }}>
          <Icon name="info" size={12} style={{ marginRight: 6, verticalAlign: 'middle' }} />
          {tr('inst.63db0e')} <b className="mono">{getInstanceIp(inst)}</b> {tr('inst.3ba030')}
        </div>
        <FormRow label={tr('inst.d01717')} hint={tr('inst.2bc74a')}>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
            {cidrs.map((cidr, i) => (
              <div key={i} style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                <TextInput
                  value={cidr}
                  onChange={v => updateCidr(i, v)}
                  placeholder={tr('inst.f67aed')}
                  mono
                />
                {cidrs.length > 1 && (
                  <button
                    type="button"
                    onClick={() => removeCidr(i)}
                    style={{
                      width: 28, height: 28, borderRadius: 4,
                      background: 'var(--danger-soft)', color: 'var(--danger)',
                      border: '1px solid var(--danger)',
                      cursor: 'pointer',
                      display: 'inline-flex', alignItems: 'center', justifyContent: 'center',
                    }}
                    title={tr('inst.86048b')}
                  ><Icon name="x" size={12} /></button>
                )}
              </div>
            ))}
            <button
              type="button"
              onClick={addCidr}
              style={{
                alignSelf: 'flex-start',
                display: 'inline-flex', alignItems: 'center', gap: 5,
                padding: '5px 10px',
                background: 'var(--bg-2)', border: '1px dashed var(--border-strong)',
                borderRadius: 4, color: 'var(--fg-1)',
                fontFamily: 'inherit', fontSize: 11,
                cursor: 'pointer',
              }}
            ><Icon name="plus" size={11} />{tr('inst.695a05')}</button>
          </div>
        </FormRow>
        {result && (
          <div style={{
            padding: '10px 12px', marginTop: 12,
            background: 'var(--accent-soft)', border: '1px solid var(--accent)',
            borderRadius: 'var(--radius-sm)', fontSize: 11.5, color: 'var(--accent)',
          }}>
            <div style={{ fontWeight: 600 }}>{result.message || tr('inst.ea7ffb')}</div>
            {result.details && (
              <div style={{ marginTop: 6, color: 'var(--fg-1)' }}>
                <div>{tr('inst.b2dd27')}<span className="mono">{result.details.oldIp || '—'}</span></div>
                <div>{tr('inst.199fd3')}<span className="mono" style={{ color: 'var(--cyan)' }}>{result.details.newIp || '—'}</span></div>
              </div>
            )}
          </div>
        )}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 8 }}>
          <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.625fb2')}</Button>
          <Button variant="primary" size="md" icon="refresh-cw" loading={saving} disabled={saving || !!result} onClick={async () => {
            setSaving(true);
            shell.showToast(tr('inst.34cf86'), { kind: 'info' });
            try {
              const j = await window.ociServices.instance.changeSpecIp({
                tenantId: String(inst.dbId ?? inst.id ?? ''),
                cidrRanges: cidrs.filter(Boolean),
              });
              if (j?.status !== 'success' && j?.success !== true) throw new Error(j?.message || tr('inst.095ee8'));
              setResult({ message: j.message || tr('inst.ea7ffb'), details: j.details || null });
              shell.showToast(j.message || tr('inst.2b3db5'), { kind: 'success' });
              window.dispatchEvent(new CustomEvent('oci:instances-changed'));
            } catch (e) {
              shell.showToast(tr('inst.ca82c1').replace('{0}',e.message || e), { kind: 'error' });
            } finally { setSaving(false); }
          }}>{tr('inst.586cd8')}</Button>
        </div>
      </div>
    );
  };
  shell.openModal({
    title: tr('inst.33acbc'),
    subtitle: <span className="mono">{inst.name}</span>,
    icon: 'refresh-cw', iconColor: 'var(--info)',
    size: 'md',
    body: <IpBody />,
  });
}

// #7 管理 IPv6 / 启用 IPv6 — machine.mgIpv6 / machine.startIpv6
function openManageIpv6Modal(shell, inst, opts = {}) {
  const isEnable = opts.mode === 'enable' || inst.ipv6 !== 'enabled';
  const Ipv6Body = () => {
    const [saving, setSaving] = React.useState(false);
    const [resultAddress, setResultAddress] = React.useState('');
    return (
      <div style={{ padding: 20 }}>
        {isEnable ? (
          <>
            <div style={{
              padding: '10px 12px',
              background: 'var(--accent-soft)',
              border: '1px solid var(--accent)',
              borderRadius: 'var(--radius-sm)',
              fontSize: 11.5, color: 'var(--accent)',
              marginBottom: 14,
            }}>
              <Icon name="info" size={12} style={{ marginRight: 6, verticalAlign: 'middle' }} />
              {tr('inst.a4a0e7')} <b>/128</b> {tr('inst.0e67d2')}
              <div style={{ marginTop: 4, color: 'var(--fg-2)' }}>{tr('inst.97f674')}</div>
            </div>
            <FormRow label={tr('inst.55fc51')} hint={tr('inst.5512eb')}>
              <TextInput placeholder={tr('inst.ca96b2')} mono />
            </FormRow>
          </>
        ) : (
          <>
            <FormRow label={tr('inst.4ae89c')}>
              <div className="mono" style={{
                padding: '7px 10px',
                background: 'var(--bg-2)',
                border: '1px solid var(--border)',
                borderRadius: 'var(--radius-sm)',
                fontSize: 12, color: 'var(--fg-0)',
                userSelect: 'text',
              }}>{Array.isArray(inst.ipv6Addresses) ? inst.ipv6Addresses.join(', ') : (inst.ipv6Addresses || tr('inst.0e3de5'))}</div>
            </FormRow>
            <div style={{
              padding: '8px 10px', marginBottom: 12,
              background: 'var(--bg-2)', border: '1px solid var(--border)',
              borderRadius: 'var(--radius-sm)', fontSize: 11, color: 'var(--fg-3)',
            }}>
              {tr('inst.11cebd')}
            </div>
          </>
        )}
        {resultAddress && (
          <div style={{
            padding: '10px 12px', marginTop: 12,
            background: 'var(--accent-soft)', border: '1px solid var(--accent)',
            borderRadius: 'var(--radius-sm)', fontSize: 11.5, color: 'var(--accent)',
          }}>
            <div style={{ fontWeight: 600 }}>{tr('inst.5b882c')}</div>
            <div style={{ marginTop: 6, color: 'var(--fg-1)' }}>{tr('inst.9d30a4')}<span className="mono">{resultAddress}</span></div>
          </div>
        )}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 8 }}>
          <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.b15d91')}</Button>
          {isEnable && !resultAddress && (
            <Button variant="primary" size="md" icon="check" loading={saving} disabled={saving} onClick={async () => {
              setSaving(true);
              shell.showToast(tr('inst.d12d33'), { kind: 'info' });
              try {
                const j = await window.ociServices.instance.enableIpv6({ tenantId: String(inst.dbId ?? inst.id ?? '') });
                if (j?.status !== 'success' && j?.success !== true) throw new Error(j?.message || tr('inst.a23bcf'));
                const address = j && j.details ? j.details.ipv6Address || '' : '';
                setResultAddress(address || tr('inst.dd71a8'));
                shell.showToast(j.message || tr('inst.8a0c0b').replace('{0}',inst.name), { kind: 'success' });
                window.dispatchEvent(new CustomEvent('oci:instances-changed'));
              } catch (e) {
                shell.showToast(tr('inst.c14002').replace('{0}',e.message || e), { kind: 'error' });
              } finally { setSaving(false); }
            }}>{tr('inst.af776f')}</Button>
          )}
        </div>
      </div>
    );
  };
  shell.openModal({
    title: isEnable ? tr('inst.af776f') : tr('inst.d2309e'),
    subtitle: <span className="mono">{inst.name}</span>,
    icon: 'globe', iconColor: 'var(--cyan)',
    size: 'md',
    body: <Ipv6Body />,
  });
}

// #8 系统重置 / DD — machine.osReset / ddOsSelect + ddPassword + ddConfirm
// ═══════════════════════════════════════════════════════════════════════
// 网络管理 · 严格对齐原项目 doubleDimple/oci-start oci_network_manage.ftl
//   /oci/network?instanceId=xxx —— VNIC 管理页,在这里以 xl modal 呈现
// ═══════════════════════════════════════════════════════════════════════
//   核心:VNIC 列表(主 + 辅) · 8 列表格
//     · 名称 (含 VNIC OCID 副行)
//     · 类型 (主 / 辅)
//     · 状态 (Available / Provisioning / Terminating)
//     · 公网 IPv4 (含复制 + 更换 IP)
//     · 私网 IPv4
//     · 子网 ID (中间省略号)
//     · IPv6 数量
//     · 操作 (查看IPv6 / 添加IPv6 / 复制子网 / 复制VNIC ID / 删除)
//   顶部按钮:查询 / 创建VNIC / 启用负载均衡 / 还原网络 / 刷新
//   子 modal:创建VNIC · IPv6 列表 · 添加 IPv6 · 删除 VNIC · 更换 IP · 负载均衡进度
// ═══════════════════════════════════════════════════════════════════════
function openNetworkManageModal(shell, inst) {
  const vcnId = inst.vcnId || '';
  const subnetId = inst.subnetId || '';

  const state = {
    queried: false,
    loading: true,
    error: '',
    vnics: [],
    lbEnabled: false,                    // 负载均衡状态
    hoveredRowId: null,
    // 统一使用 <RowActionMenu>(MIGRATION.md §10.1)
    menuFor: null,                       // { vnic, anchorEl }
  };

  // ─── 工具函数 ──────────────────────────────────
  const ellipsisMiddle = (str, max) => {
    if (!str || str.length <= max) return str;
    const half = Math.floor((max - 3) / 2);
    return str.slice(0, half) + '...' + str.slice(-half);
  };
  const copyText = (text, label) => {
    if (!text) {
      shell.showToast(tr('inst.96beb7').replace('{0}',label || tr('inst.content')), { kind: 'warn', duration: 1800 });
      return Promise.resolve(false);
    }
    return navigator.clipboard.writeText(text)
      .then(() => {
        shell.showToast(tr('inst.513872').replace('{0}',label || ''), { kind: 'info', duration: 1500 });
        return true;
      })
      .catch(() => {
        shell.showToast(tr('inst.900931').replace('{0}',label || ''), { kind: 'warn', duration: 2200 });
        return false;
      });
  };

  const normalizeVnic = (v) => ({
    ...v,
    vnicId: v.vnicId || v.id || '',
    name: v.vnicDisplayName || v.name || v.instanceName || 'VNIC',
    isPrimary: Boolean(v.isPrimary),
    state: v.lifecycleState || v.state || 'UNKNOWN',
    publicIp: v.publicIp || '', privateIp: v.privateIp || '', subnetId: v.subnetId || '',
    ipv6Addresses: Array.isArray(v.ipv6Addresses) ? v.ipv6Addresses : [],
  });
  const loadVnics = async (refresh = false) => {
    state.loading = true; state.error = ''; render();
    try {
      const payload = refresh
        ? await window.ociServices.instance.vnicRefresh({ instanceId: String(inst.instanceId ?? '') })
        : await window.ociServices.instance.vnicLoadData({ instanceId: String(inst.instanceId ?? '') });
      if (!payload?.success) throw new Error(payload?.message || tr('inst.4e5cad'));
      const data = payload.data || {};
      state.vnics = (data.vnicList || []).map(normalizeVnic);
      state.queried = true;
    } catch (e) { state.error = e.message || String(e); state.vnics = []; }
    finally { state.loading = false; render(); }
  };

  // ─── 子 modal:创建 VNIC ──────────────────────────
  const openCreateVnicModal = () => {
    const s2 = { subnetId, count: 1 };
    const paint = () => shell.openModal({
      title: tr('inst.22d3e8'),
      subtitle: <span>{tr('inst.935e96')} <span className="mono">{inst.name}</span> {tr('inst.d9fa32')}</span>,
      icon: 'plus',
      iconColor: 'var(--accent)',
      size: 'md',
      body: (
        <div style={{ padding: 20 }}>
          <div style={{
            padding: '10px 12px', marginBottom: 14,
            background: 'var(--info-soft)', border: '1px solid var(--info)',
            borderRadius: 6, fontSize: 11.5, color: 'var(--fg-1)', lineHeight: 1.6,
          }}>
            <Icon name="info" size={11} style={{ verticalAlign: 'middle', marginRight: 5, color: 'var(--info)' }} />
            {tr('inst.0c5f29')}<b>{tr('inst.b8865d')}</b>{tr('inst.b3234f')} <b>32</b> {tr('inst.b38efb')}
          </div>

          <FormRow label={tr('inst.58b4f3')} required hint={tr('inst.45ab8e')}>
            <TextInput value={s2.subnetId} onChange={v => { s2.subnetId = v; paint(); }} mono placeholder="ocid1.subnet.oc1..." />
          </FormRow>

          <FormRow label={tr('inst.77143a')} required hint={tr('inst.f60bef')}>
            <NumberInput value={s2.count} onChange={v => { s2.count = Math.max(1, Math.min(31 - state.vnics.length + 1, v)); paint(); }}
              min={1} max={Math.max(1, 32 - state.vnics.length)} />
          </FormRow>
        </div>
      ),
      footer: (
        <>
          <Button variant="ghost" size="md" onClick={() => { shell.closeModal(); render(); }}>{tr('inst.625fb2')}</Button>
          <Button variant="primary" size="md" icon="check"
            onClick={() => {
              if (!s2.subnetId.trim()) { shell.showToast(tr('inst.c5e6bb'), { kind: 'warn' }); return; }
              window.ociServices.instance.vnicCreate({ instanceId: String(inst.instanceId ?? ''), subnetId: s2.subnetId.trim(), vnicCount: s2.count, ipv6CountPerVnic: 0 })
                .then(j => {
                  if (!j?.success) throw new Error(j?.message || tr('inst.fdd1a5'));
                  shell.closeModal(); shell.showToast(j.message || tr('inst.0363ad').replace('{0}',s2.count), { kind: 'success' });
                  loadVnics(true);
                })
                .catch(e => shell.showToast(tr('inst.18d423').replace('{0}',e.message || e), { kind: 'error' }));
            }}
          >{tr('inst.d9ac92')}</Button>
        </>
      ),
    });
    paint();
  };

  // ─── 子 modal:查看 IPv6 列表 ─────────────────────
  const openIpv6ListModal = (vnic) => {
    const paint = () => shell.openModal({
      title: tr('inst.b25c10'),
      subtitle: <span><span className="mono">{vnic.name}</span> {tr('inst.632605')} <b>{vnic.ipv6Addresses.length}</b> {tr('inst.8ab2ac')}</span>,
      icon: 'globe',
      iconColor: 'var(--cyan)',
      size: 'md',
      body: (
        <div style={{ padding: 20 }}>
          {vnic.ipv6Addresses.length === 0 ? (
            <div style={{ padding: '30px 20px', textAlign: 'center', color: 'var(--fg-3)', fontSize: 12,
              background: 'var(--bg-2)', border: '1px dashed var(--border)', borderRadius: 6 }}>
              <Icon name="globe" size={26} style={{ opacity: 0.35, marginBottom: 8 }} />
              <div>{tr('inst.62b1c4')}</div>
              <div style={{ marginTop: 4, fontSize: 10.5, color: 'var(--fg-3)' }}>{tr('inst.78e646')}</div>
            </div>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
              {vnic.ipv6Addresses.map((ip, i) => (
                <div key={ip} style={{
                  display: 'flex', alignItems: 'center', gap: 10,
                  padding: '10px 12px',
                  background: 'var(--bg-1)', border: '1px solid var(--border)',
                  borderRadius: 6,
                }}>
                  <span style={{
                    width: 24, height: 24, borderRadius: '50%',
                    background: 'var(--cyan-soft)', color: 'var(--cyan)',
                    display: 'inline-flex', alignItems: 'center', justifyContent: 'center',
                    fontSize: 10, fontWeight: 700,
                  }} className="num">{i + 1}</span>
                  <span className="mono" style={{ flex: 1, fontSize: 11.5, color: 'var(--fg-0)' }}>{ip}</span>
                  <button onClick={() => copyText(ip, ' IPv6')}
                    style={{ padding: '3px 8px', background: 'var(--bg-2)', color: 'var(--fg-1)',
                      border: '1px solid var(--border)', borderRadius: 3, cursor: 'pointer',
                      fontSize: 10.5, fontFamily: 'inherit', display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                    <Icon name="copy" size={10} />{tr('inst.79d3ab')}
                  </button>
                  <button onClick={() => shell.openConfirm({
                    title: tr('inst.d5ff3b').replace('{0}',ellipsisMiddle(ip, 30)),
                    body: <div>{tr('inst.8e5329')}</div>,
                    danger: true, confirmLabel: tr('inst.2f4aad'),
                    onConfirm: async () => {
                      try {
                        const j = await window.ociServices.instance.vnicDeleteIpv6({ instanceId: String(inst.instanceId ?? ''), vnicId: vnic.vnicId, ipv6Address: ip });
                        if (!j?.success) throw new Error(j?.message || tr('inst.f98da4'));
                        vnic.ipv6Addresses = vnic.ipv6Addresses.filter(x => x !== ip);
                        shell.showToast(tr('inst.9a24b8'), { kind: 'warn' }); paint();
                      } catch (e) { shell.showToast(tr('inst.4d3447').replace('{0}',e.message || e), { kind: 'error' }); }
                    },
                  })}
                    style={{ padding: '3px 8px', background: 'var(--bg-2)', color: 'var(--danger)',
                      border: '1px solid var(--border)', borderRadius: 3, cursor: 'pointer',
                      fontSize: 10.5, fontFamily: 'inherit', display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                    <Icon name="trash-2" size={10} />
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>
      ),
      footer: (
        <>
          <Button variant="ghost" size="md" onClick={() => { shell.closeModal(); render(); }}>{tr('inst.b15d91')}</Button>
          <Button variant="primary" size="md" icon="plus"
            onClick={() => { shell.closeModal(); openAddIpv6Modal(vnic); }}
          >{tr('inst.852d00')}</Button>
        </>
      ),
    });
    paint();
  };

  // ─── 子 modal:添加 IPv6 ─────────────────────────
  const openAddIpv6Modal = (vnic) => {
    const s2 = { count: 1, mode: 'auto', manualIp: '', confirmedReset: false };
    const paint = () => shell.openModal({
      title: tr('inst.d00c2f'),
      subtitle: <span><span className="mono">{vnic.name}</span> {tr('inst.7e1961')} {vnic.ipv6Addresses.length} {tr('inst.03561f')}</span>,
      icon: 'plus',
      iconColor: 'var(--cyan)',
      size: 'md',
      body: (
        <div style={{ padding: 20 }}>
          {/* NOTE: 后端 VnicManagementController.createIpv6 在分配后会自动调用 resetInstance 强制重启实例，必须显式告知风险 */}
          <div style={{
            padding: '10px 12px', marginBottom: 14,
            background: 'var(--danger-soft)', border: '1px solid var(--danger)',
            borderRadius: 6, fontSize: 12, color: 'var(--fg-0)', lineHeight: 1.6,
          }}>
            <Icon name="alert-triangle" size={13} style={{ verticalAlign: 'middle', marginRight: 6, color: 'var(--danger)' }} />
            <b>高危操作提醒：</b>为 VNIC 分配新 IPv6 后，后端会自动对当前实例执行<b>强制重启（RESET）</b>以使网卡配置生效，期间 SSH 与业务连接会短暂中断。
          </div>

          <FormRow label="VNIC ID" hint={tr('inst.85541b')}>
            <div style={{
              padding: '6px 10px', background: 'var(--bg-2)',
              border: '1px solid var(--border)', borderRadius: 4,
              fontSize: 11, color: 'var(--fg-2)',
            }} className="mono">{vnic.vnicId}</div>
          </FormRow>

          <FormRow label={tr('inst.c10029')}>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
              {[
                { id: 'auto',   label: tr('inst.4fb763'), desc: tr('inst.669867') },
                { id: 'manual', label: tr('inst.ab3b52'), desc: tr('inst.83267a') },
              ].map(m => (
                <label key={m.id} style={{
                  padding: '8px 10px', cursor: 'pointer',
                  background: s2.mode === m.id ? 'var(--cyan-soft)' : 'var(--bg-2)',
                  border: '1.5px solid ' + (s2.mode === m.id ? 'var(--cyan)' : 'var(--border)'),
                  borderRadius: 5,
                }}>
                  <input type="radio" checked={s2.mode === m.id}
                    onChange={() => { s2.mode = m.id; paint(); }}
                    style={{ display: 'none' }} />
                  <div style={{ fontSize: 12, fontWeight: 600, color: s2.mode === m.id ? 'var(--cyan)' : 'var(--fg-0)' }}>{m.label}</div>
                  <div style={{ fontSize: 10.5, color: 'var(--fg-3)', marginTop: 2 }}>{m.desc}</div>
                </label>
              ))}
            </div>
          </FormRow>

          {s2.mode === 'auto' ? (
            <FormRow label={tr('inst.77143a')} hint={tr('inst.827e38')}>
              <NumberInput value={s2.count} onChange={v => { s2.count = Math.max(1, Math.min(32 - vnic.ipv6Addresses.length, v)); paint(); }}
                min={1} max={Math.max(1, 32 - vnic.ipv6Addresses.length)} />
            </FormRow>
          ) : (
            <FormRow label={tr('inst.2f9570')} required>
              <TextInput value={s2.manualIp} onChange={v => { s2.manualIp = v; paint(); }} mono
                placeholder="2603:c020:6:e400::1" />
            </FormRow>
          )}

          <label style={{
            display: 'flex', alignItems: 'center', gap: 8, marginTop: 12,
            padding: '8px 10px', borderRadius: 6, cursor: 'pointer',
            background: 'var(--bg-2)', border: '1px solid ' + (s2.confirmedReset ? 'var(--danger)' : 'var(--border)'),
            fontSize: 12, color: 'var(--fg-1)',
          }}>
            <input
              type="checkbox"
              checked={s2.confirmedReset}
              onChange={e => { s2.confirmedReset = e.target.checked; paint(); }}
            />
            <span>我已知晓新增 IPv6 将触发实例强制重启（RESET），确认继续执行</span>
          </label>
        </div>
      ),
      footer: (
        <>
          <Button variant="ghost" size="md" onClick={() => { shell.closeModal(); render(); }}>{tr('inst.625fb2')}</Button>
          <Button variant="danger" size="md" icon="alert-triangle" disabled={!s2.confirmedReset}
            onClick={() => {
              if (!s2.confirmedReset) {
                shell.showToast('请先勾选确认实例强制重启风险提示', { kind: 'warn' });
                return;
              }
              if (s2.mode === 'manual') {
                if (!s2.manualIp.trim() || !/^[0-9a-f:]+$/i.test(s2.manualIp)) {
                  shell.showToast(tr('inst.ca37ed'), { kind: 'warn' }); return;
                }
                shell.showToast(tr('inst.bf49c8'), { kind: 'warn' });
                return;
              } else {
                window.ociServices.instance.vnicCreateIpv6({ instanceId: String(inst.instanceId ?? ''), vnicId: vnic.vnicId, ipv6Count: s2.count })
                  .then(j => { if (!j?.success) throw new Error(j?.message || tr('inst.9508c4')); shell.closeModal(); shell.showToast(j.message || tr('inst.6ed8f4'), { kind: 'success' }); loadVnics(true); })
                  .catch(e => shell.showToast(tr('inst.82ac65').replace('{0}',e.message || e), { kind: 'error' }));
                return;
              }
            }}
          >确认分配并重启</Button>
        </>
      ),
    });
    paint();
  };

  // ─── 子 modal:更换公网 IP ───────────────────────
  const openSwitchIpModal = (vnic) => {
    let running = false;
    let outcome = null;
    let cidrs = [''];
    const paint = () => shell.openModal({
      title: tr('inst.557852'),
      subtitle: <span>{tr('inst.935e96')} <span className="mono">{vnic.name}</span> {tr('inst.754539')}</span>,
      icon: 'refresh-cw',
      iconColor: 'var(--orange)',
      size: 'sm',
      dismissable: !running,
      body: (
        <div style={{ padding: 20 }}>
          <div style={{
            padding: '10px 12px', marginBottom: 14,
            background: 'var(--danger-soft)', border: '1px solid var(--danger)',
            borderRadius: 6, fontSize: 11.5, color: 'var(--fg-1)', lineHeight: 1.6,
          }}>
            <Icon name="alert-triangle" size={11} style={{ verticalAlign: 'middle', marginRight: 5, color: 'var(--danger)' }} />
            {tr('inst.2bda4c')} <span className="mono" style={{ color: 'var(--fg-0)', fontWeight: 500 }}>{vnic.publicIp}</span> {tr('inst.a2e5e4')}<b>{tr('inst.cbdcab')}</b>{tr('inst.d4af6c')}<b>{tr('inst.f6d148')}</b>{tr('inst.1f1481')}
          </div>
          <div style={{ display: 'flex', gap: 10, alignItems: 'center', padding: 12,
            background: 'var(--bg-2)', border: '1px solid var(--border)', borderRadius: 6 }}>
            <span className="mono" style={{ color: 'var(--fg-2)', fontSize: 12 }}>{vnic.publicIp}</span>
            <Icon name="arrow-right" size={13} style={{ color: 'var(--fg-3)' }} />
            <span className="mono" style={{ color: 'var(--orange)', fontSize: 12, fontWeight: 500 }}>{tr('inst.36bc63')}</span>
          </div>
          <FormRow label={tr('inst.50d4ae')} hint={tr('inst.2bc74a')}>
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
              {cidrs.map((cidr, index) => (
                <div key={index} style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                  <TextInput
                    value={cidr}
                    onChange={value => { cidrs[index] = value; paint(); }}
                    placeholder={tr('inst.5462e5')}
                    mono
                  />
                  {cidrs.length > 1 && (
                    <button type="button" onClick={() => { cidrs = cidrs.filter((_, i) => i !== index); paint(); }}
                      style={{ width: 28, height: 28, borderRadius: 4, background: 'var(--danger-soft)', color: 'var(--danger)', border: '1px solid var(--danger)', cursor: 'pointer', display: 'inline-flex', alignItems: 'center', justifyContent: 'center' }}
                      title={tr('inst.86048b')}><Icon name="x" size={12} /></button>
                  )}
                </div>
              ))}
              <button type="button" onClick={() => { cidrs = [...cidrs, '']; paint(); }}
                style={{ alignSelf: 'flex-start', display: 'inline-flex', alignItems: 'center', gap: 5, padding: '5px 10px', background: 'var(--bg-2)', border: '1px dashed var(--border-strong)', borderRadius: 4, color: 'var(--fg-1)', fontFamily: 'inherit', fontSize: 11, cursor: 'pointer' }}>
                <Icon name="plus" size={11} />{tr('inst.f0f9a9')}
              </button>
            </div>
          </FormRow>
          {outcome && (
            <div style={{ marginTop: 12, padding: '10px 12px', background: 'var(--accent-soft)', border: '1px solid var(--accent)', borderRadius: 6, fontSize: 11.5, color: 'var(--accent)' }}>
              <div style={{ fontWeight: 600 }}>{outcome.message || tr('inst.ea7ffb')}</div>
              {outcome.details && <div style={{ marginTop: 6, color: 'var(--fg-1)' }}>
                <div>{tr('inst.b2dd27')}<span className="mono">{outcome.details.oldIp || '—'}</span></div>
                <div>{tr('inst.199fd3')}<span className="mono" style={{ color: 'var(--cyan)' }}>{outcome.details.newIp || '—'}</span></div>
              </div>}
            </div>
          )}
        </div>
      ),
      footer: (
        <>
          <Button variant="ghost" size="md" onClick={() => { shell.closeModal(); render(); }}>{tr('inst.625fb2')}</Button>
          <Button variant="orange" size="md" icon="refresh-cw" loading={running} disabled={running || !!outcome}
            onClick={async () => {
              running = true; paint();
              try {
                const j = await window.ociServices.instance.vnicChangeSpecIp({
                  instanceId: String(inst.instanceId ?? ''),
                  vnicId: vnic.vnicId,
                  cidrRanges: cidrs.map(value => String(value || '').trim()).filter(Boolean),
                });
                if (j?.status !== 'success' && j?.success !== true) throw new Error(j?.message || tr('inst.095ee8'));
                outcome = { message: j.message || tr('inst.ea7ffb'), details: j.details || null };
                shell.showToast(outcome.message, { kind: 'success' });
                loadVnics(true);
              } catch (e) {
                shell.showToast(tr('inst.ca82c1').replace('{0}',e.message || e), { kind: 'error' });
              } finally { running = false; paint(); }
            }}
          >{tr('inst.a9a81b')}</Button>
        </>
      ),
    });
    paint();
  };

  // ─── 子 modal:删除 VNIC ─────────────────────────
  const openDeleteVnicModal = (vnic) => {
    shell.openConfirm({
      title: tr('inst.f86bf5').replace('{0}',vnic.name),
      body: (
        <div>
          {tr('inst.585470')}<b>{tr('inst.224555')}</b>。
          <ul style={{ margin: '6px 0 0', paddingLeft: 18, color: 'var(--fg-2)', fontSize: 11.5 }}>
            <li>{tr('inst.253176')} <span className="mono">{vnic.publicIp}</span></li>
            <li>{tr('inst.715eee')} <span className="mono">{vnic.privateIp}</span></li>
            <li>{tr('inst.7383df')} <b>{vnic.ipv6Addresses.length}</b> {tr('inst.930882')}</li>
          </ul>
          <div style={{ marginTop: 8, color: 'var(--danger)' }}>{tr('inst.a2eaaa')}</div>
        </div>
      ),
      danger: true,
      confirmLabel: tr('inst.631cd2'),
      onConfirm: async () => {
        try {
          const j = await window.ociServices.instance.vnicDelete({ instanceId: String(inst.instanceId ?? ''), vnicId: vnic.vnicId });
          if (!j?.success) throw new Error(j?.message || tr('inst.b3ac98'));
          shell.showToast(tr('inst.1e5301').replace('{0}',vnic.name), { kind: 'warn' }); loadVnics(true);
        } catch (e) { shell.showToast(tr('inst.a8f72d').replace('{0}',e.message || e), { kind: 'error' }); }
      },
    });
  };

  // 后端仅返回最终结果；不再用定时器伪造进度或成功。
  const openLoadBalancerModal = (mode) => {
    const action = mode === 'enable'
      ? window.ociServices.instance.vnicConfigureLoadBalancer
      : window.ociServices.instance.vnicRestoreNetwork;
    shell.openConfirm({
      title: mode === 'enable' ? tr('inst.d57124') : tr('inst.3aa0a7'),
      body: <div>{tr('inst.0742e4')} <b className="mono">{inst.name}</b> {tr('inst.07b841')}</div>,
      danger: mode !== 'enable',
      confirmLabel: mode === 'enable' ? tr('inst.7854b5') : tr('inst.69de8d'),
      onConfirm: async () => {
        try {
          const j = await action({ instanceId: String(inst.instanceId ?? '') });
          if (!j?.success) throw new Error(j?.message || tr('inst.e276f8'));
          state.lbEnabled = mode === 'enable';
          shell.showToast(j.message || (mode === 'enable' ? tr('inst.c08348') : tr('inst.467949')), { kind: 'success' });
          render();
        } catch (e) { shell.showToast(tr('inst.522816').replace('{0}',e.message || e), { kind: 'error' }); }
      },
    });
  };

  // ─── 主 modal 渲染 ────────────────────────────────
  const stateBadge = (s) => {
    const cfg = {
      ATTACHED:      { color: 'var(--accent)',  bg: 'var(--accent-soft)',  icon: 'check-circle' },
      AVAILABLE:     { color: 'var(--accent)',  bg: 'var(--accent-soft)',  icon: 'check-circle' },
      ACTIVE:        { color: 'var(--accent)',  bg: 'var(--accent-soft)',  icon: 'check-circle' },
      ATTACHING:     { color: 'var(--orange)',  bg: 'var(--orange-soft)',  icon: 'loader' },
      PROVISIONING:  { color: 'var(--orange)',  bg: 'var(--orange-soft)',  icon: 'loader' },
      DETACHED:      { color: 'var(--danger)',  bg: 'var(--danger-soft)',  icon: 'x-circle' },
      DETACHING:     { color: 'var(--danger)',  bg: 'var(--danger-soft)',  icon: 'x-circle' },
      TERMINATING:   { color: 'var(--orange)',  bg: 'var(--orange-soft)',  icon: 'x-circle' },
      TERMINATED:    { color: 'var(--danger)',  bg: 'var(--danger-soft)',  icon: 'x-circle' },
    }[String(s || '').toUpperCase()] || { color: 'var(--fg-3)', bg: 'var(--bg-3)', icon: 'circle' };
    return (
      <span style={{
        display: 'inline-flex', alignItems: 'center', gap: 4,
        padding: '1px 8px', borderRadius: 3,
        background: cfg.bg, color: cfg.color,
        fontSize: 10.5, fontWeight: 500,
      }}>
        <Icon name={cfg.icon} size={10} />{s || '—'}
      </span>
    );
  };

  const render = () => {
    const primaryCount = state.vnics.filter(v => v.isPrimary).length;
    const secondaryCount = state.vnics.length - primaryCount;
    const totalIpv6 = state.vnics.reduce((sum, v) => sum + v.ipv6Addresses.length, 0);

    shell.openModal({
      title: tr('inst.2f6dbb'),
      subtitle: (
        <span>
          <span className="mono">{inst.name}</span> · <span className="mono" style={{ color: 'var(--fg-3)' }}>{inst.region}</span> · VCN &amp; VNIC Management
        </span>
      ),
      icon: 'share-2',
      iconColor: 'var(--info)',
      size: 'xl',
      body: (
        <div style={{ padding: 16 }}>
          {/* 顶部信息 + 操作栏 */}
          <div style={{
            display: 'flex', alignItems: 'center', gap: 10,
            padding: 12, marginBottom: 12,
            background: 'var(--bg-2)', border: '1px solid var(--border)',
            borderRadius: 8, flexWrap: 'wrap',
          }}>
            <Icon name="share-2" size={14} style={{ color: 'var(--info)' }} />
            <span style={{ fontSize: 12, color: 'var(--fg-0)', fontWeight: 600 }}>{tr('inst.698d6d')}</span>
            <span style={{ fontSize: 11, color: 'var(--fg-3)' }}>
              {tr('inst.c6a084')} <span className="num" style={{ color: 'var(--accent)', fontWeight: 600 }}>{primaryCount}</span>
              {tr('inst.5a16a3')} <span className="num" style={{ color: 'var(--info)', fontWeight: 600 }}>{secondaryCount}</span>
              · IPv6 <span className="num" style={{ color: 'var(--cyan)', fontWeight: 600 }}>{totalIpv6}</span>
            </span>
            {state.lbEnabled && (
              <span style={{
                padding: '2px 8px', background: 'var(--violet-soft)', color: 'var(--violet)',
                borderRadius: 3, fontSize: 10, fontWeight: 600,
                display: 'inline-flex', alignItems: 'center', gap: 4,
              }}>
                <Icon name="zap" size={10} />{tr('inst.b5f579')}
              </span>
            )}
            <div style={{ flex: 1 }} />
            <Button size="sm" variant="cyan" icon="refresh-cw"
              onClick={() => loadVnics(true)}
            >{tr('inst.694fc5')}</Button>
            <Button size="sm" variant="primary" icon="plus"
              onClick={openCreateVnicModal}
              disabled={state.vnics.length >= 32}
            >{tr('inst.22d3e8')}</Button>
            {state.lbEnabled ? (
              <Button size="sm" variant="orange" icon="rotate-ccw"
                onClick={() => openLoadBalancerModal('restore')}
              >{tr('inst.554819')}</Button>
            ) : (
              <Button size="sm" variant="violet" icon="zap"
                onClick={() => openLoadBalancerModal('enable')}
              >{tr('inst.d57124')}</Button>
            )}
          </div>

          {/* VCN 概览卡 */}
          <div style={{
            display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8, marginBottom: 12,
          }}>
            <div style={{
              padding: 10, background: 'var(--bg-1)', border: '1px solid var(--border)', borderRadius: 6,
              display: 'flex', alignItems: 'center', gap: 10,
            }}>
              <Icon name="cloud" size={14} style={{ color: 'var(--info)' }} />
              <div style={{ flex: 1, minWidth: 0 }}>
                <div style={{ fontSize: 10.5, color: 'var(--fg-3)', fontWeight: 600, textTransform: 'uppercase', letterSpacing: 0.4 }}>VCN</div>
                <div className="mono" title={vcnId} style={{ fontSize: 11, color: 'var(--fg-0)', marginTop: 2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                  {ellipsisMiddle(vcnId, 44)}
                </div>
              </div>
              {vcnId && <button onClick={() => copyText(vcnId, ' VCN ID')}
                style={{ padding: '3px 8px', background: 'var(--bg-2)', color: 'var(--fg-2)',
                  border: '1px solid var(--border)', borderRadius: 3, cursor: 'pointer',
                  fontSize: 10, fontFamily: 'inherit' }}>{tr('inst.79d3ab')}</button>}
            </div>
            <div style={{
              padding: 10, background: 'var(--bg-1)', border: '1px solid var(--border)', borderRadius: 6,
              display: 'flex', alignItems: 'center', gap: 10,
            }}>
              <Icon name="layers" size={14} style={{ color: 'var(--accent)' }} />
              <div style={{ flex: 1, minWidth: 0 }}>
                <div style={{ fontSize: 10.5, color: 'var(--fg-3)', fontWeight: 600, textTransform: 'uppercase', letterSpacing: 0.4 }}>SUBNET</div>
                <div className="mono" title={subnetId} style={{ fontSize: 11, color: 'var(--fg-0)', marginTop: 2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                  {ellipsisMiddle(subnetId, 44)}
                </div>
              </div>
              {subnetId && <button onClick={() => copyText(subnetId, ' Subnet ID')}
                style={{ padding: '3px 8px', background: 'var(--bg-2)', color: 'var(--fg-2)',
                  border: '1px solid var(--border)', borderRadius: 3, cursor: 'pointer',
                  fontSize: 10, fontFamily: 'inherit' }}>{tr('inst.79d3ab')}</button>}
            </div>
          </div>

          {/* VNIC 表格 */}
          <div style={{ background: 'var(--bg-1)', border: '1px solid var(--border)', borderRadius: 8, overflow: 'hidden' }}>
            <div style={{
              padding: '10px 14px', borderBottom: '1px solid var(--border)', background: 'var(--bg-2)',
              display: 'flex', alignItems: 'center', gap: 6,
            }}>
              <Icon name="list" size={13} style={{ color: 'var(--fg-2)' }} />
              <span style={{ fontSize: 12, fontWeight: 600, color: 'var(--fg-0)' }}>{tr('inst.4a5d7d')}</span>
              <span className="num" style={{ color: 'var(--fg-3)', fontSize: 11 }}>({state.vnics.length})</span>
            </div>

            <div style={{ overflowX: 'auto', overflowY: 'auto', maxHeight: 440 }}>
              <table style={{ width: '100%', minWidth: 980, borderCollapse: 'separate', borderSpacing: 0, fontSize: 12 }}>
                <thead>
                  <tr>
                    {[
                      // 严格对齐原项目 oci_network_manage.ftl — 8 列
                      { h: tr('inst.d7ec2d') },
                      { h: tr('inst.226b09'),       w: 60,  align: 'center' },
                      { h: tr('inst.3fea7c'),       w: 110, align: 'center' },
                      { h: tr('inst.0a77f5'),  w: 200 },
                      { h: tr('inst.eec4ca'),  w: 130 },
                      { h: tr('inst.58b4f3'),    w: 180 },
                      { h: 'IPv6',       w: 70,  align: 'center' },
                      { h: tr('inst.2b6bc0'),       w: 60,  align: 'center' },
                    ].map((c, i) => (
                      <th key={i} style={{
                        textAlign: c.align || 'center', padding: '9px 12px', width: c.w,
                        background: 'var(--bg-2)', color: 'var(--fg-3)',
                        fontSize: 10.5, fontWeight: 600, textTransform: 'uppercase', letterSpacing: 0.5,
                        borderBottom: '1px solid var(--border)',
                        position: 'sticky', top: 0, zIndex: 1,
                      }}>{c.h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {state.loading ? (
                    <tr><td colSpan={8} style={{ padding: 60, textAlign: 'center', color: 'var(--fg-3)', fontSize: 12 }}>{tr('inst.c36383')}</td></tr>
                  ) : state.error ? (
                    <tr><td colSpan={8} style={{ padding: 40, textAlign: 'center', color: 'var(--danger)', fontSize: 12 }}><Icon name="alert-circle" size={20} /><div style={{ marginTop: 8 }}>{state.error}</div></td></tr>
                  ) : state.vnics.length === 0 ? (
                    <tr>
                      <td colSpan={8} style={{ padding: 60, textAlign: 'center', color: 'var(--fg-3)', fontSize: 12 }}>
                        <Icon name="share-2" size={28} style={{ opacity: 0.35, marginBottom: 8 }} />
                        <div>{tr('inst.88b2c7')}</div>
                      </td>
                    </tr>
                  ) : state.vnics.map((v, i) => (
                    <tr key={v.vnicId} style={{
                      background: i % 2 === 1 ? 'color-mix(in oklab, var(--bg-2) 30%, transparent)' : 'transparent',
                    }}>
                      {/* 名称 + VNIC ID 副行 —— 上下留白拉开层级 */}
                      <td style={{ padding: '12px 14px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                        <div style={{
                          fontSize: 13, color: 'var(--fg-0)', fontWeight: 500,
                          lineHeight: 1.35, marginBottom: 5,
                        }}>{ellipsisMiddle(v.name, 24)}</div>
                        <div className="mono" title={v.vnicId} style={{
                          display: 'inline-flex', alignItems: 'center', gap: 5,
                          padding: '1px 6px',
                          background: 'var(--bg-2)',
                          borderRadius: 3,
                          fontSize: 10, color: 'var(--fg-3)',
                          letterSpacing: 0.2,
                          maxWidth: '100%',
                        }}>
                          <Icon name="fingerprint" size={9} style={{ color: 'var(--fg-3)', flexShrink: 0 }} />
                          <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                            {ellipsisMiddle(v.vnicId, 24)}
                          </span>
                        </div>
                      </td>
                      {/* 类型 */}
                      <td style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                        <span style={{
                          padding: '1px 8px', borderRadius: 3, fontSize: 10, fontWeight: 700,
                          background: v.isPrimary ? 'var(--accent-soft)' : 'var(--info-soft)',
                          color: v.isPrimary ? 'var(--accent)' : 'var(--info)',
                        }}>{v.isPrimary ? tr('inst.7bbc73') : tr('inst.10153a')}</span>
                      </td>
                      {/* 状态 */}
                      <td style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                        {stateBadge(v.state)}
                      </td>
                      {/* 公网 IPv4 + 操作图标 */}
                      <td style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}>
                          <span className="mono" style={{ fontSize: 11.5, color: 'var(--cyan)' }}>{v.publicIp}</span>
                          <button onClick={() => copyText(v.publicIp, tr('inst.ac168c'))} title={tr('inst.79d3ab')} disabled={!v.publicIp}
                            style={{ padding: 2, background: 'transparent', color: 'var(--fg-3)',
                              border: 'none', cursor: 'pointer', borderRadius: 2, display: 'inline-flex' }}
                            onMouseOver={e => e.currentTarget.style.color = 'var(--info)'}
                            onMouseOut={e => e.currentTarget.style.color = 'var(--fg-3)'}>
                            <Icon name="copy" size={11} />
                          </button>
                          <button onClick={() => openSwitchIpModal(v)} title={tr('inst.282cb4')}
                            style={{ padding: 2, background: 'transparent', color: 'var(--fg-3)',
                              border: 'none', cursor: 'pointer', borderRadius: 2, display: 'inline-flex' }}
                            onMouseOver={e => e.currentTarget.style.color = 'var(--orange)'}
                            onMouseOut={e => e.currentTarget.style.color = 'var(--fg-3)'}>
                            <Icon name="refresh-cw" size={11} />
                          </button>
                        </span>
                      </td>
                      {/* 私网 IPv4 */}
                      <td style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                        <span className="mono" style={{ fontSize: 11.5, color: 'var(--fg-1)' }}>{v.privateIp}</span>
                      </td>
                      {/* 子网 ID */}
                      <td title={v.subnetId} style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                        <span className="mono" style={{ fontSize: 10.5, color: 'var(--fg-2)' }}>{ellipsisMiddle(v.subnetId, 22)}</span>
                      </td>
                      {/* IPv6 数量 */}
                      <td style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                        <button onClick={() => openIpv6ListModal(v)}
                          style={{
                            padding: '2px 10px', background: v.ipv6Addresses.length > 0 ? 'var(--cyan-soft)' : 'var(--bg-3)',
                            color: v.ipv6Addresses.length > 0 ? 'var(--cyan)' : 'var(--fg-3)',
                            border: '1px solid ' + (v.ipv6Addresses.length > 0 ? 'var(--cyan)' : 'var(--border)'),
                            borderRadius: 3, cursor: 'pointer',
                            fontSize: 11, fontFamily: 'inherit', fontWeight: 600,
                          }}
                          className="num">{v.ipv6Addresses.length}</button>
                      </td>
                      {/* 操作 · 更多菜单 —— 使用统一的 <RowActionMenu>(MIGRATION.md §10.1) */}
                      <td style={{ padding: '9px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)' }}>
                        <button type="button"
                          onClick={e => {
                            e.stopPropagation();
                            if (state.menuFor?.vnic === v) { state.menuFor = null; render(); return; }
                            state.menuFor = { vnic: v, anchorEl: e.currentTarget };
                            render();
                          }}
                          style={{
                            width: 26, height: 26, borderRadius: 4,
                            background: state.menuFor?.vnic === v ? 'var(--accent)' : 'var(--bg-2)',
                            border: '1px solid ' + (state.menuFor?.vnic === v ? 'var(--accent)' : 'var(--border)'),
                            color: state.menuFor?.vnic === v ? 'var(--accent-fg)' : 'var(--fg-1)',
                            cursor: 'pointer',
                            display: 'inline-flex', alignItems: 'center', justifyContent: 'center',
                            transition: 'background 100ms',
                          }}
                          title={tr('inst.2b6bc0')}>
                          <Icon name="more-horizontal" size={12} />
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>

          {/* 统一的行操作菜单 · 见 MIGRATION.md §10.1 <RowActionMenu> */}
          {state.menuFor && (() => {
            const v = state.menuFor.vnic;
            const items = [
              { id: 'view-ipv6',   label: tr('inst.cc5a46').replace('{0}',v.ipv6Addresses.length), icon: 'eye',    color: 'var(--info)' },
              { id: 'add-ipv6',    label: tr('inst.852d00'),                              icon: 'plus',   color: 'var(--cyan)' },
            ];
            // 原项目仅在后端确实返回对应 ID 时显示复制入口。
            if (v.subnetId) items.push({ id: 'copy-subnet', label: tr('inst.fc90ee'), icon: 'copy' });
            if (v.vnicId) items.push({ id: 'copy-vnic', label: tr('inst.5e173a'), icon: 'copy' });
            if (!v.isPrimary) {
              items.push({ id: 'delete', label: tr('inst.4cfdd7'), icon: 'trash-2', color: 'var(--danger)' });
            }
            const header = (
              <>
                <span style={{
                  padding: '1px 6px', borderRadius: 3, fontSize: 9.5, fontWeight: 700,
                  background: v.isPrimary ? 'var(--accent-soft)' : 'var(--info-soft)',
                  color: v.isPrimary ? 'var(--accent)' : 'var(--info)',
                }}>{v.isPrimary ? tr('inst.7bbc73') : tr('inst.10153a')}</span>
                <span className="mono" style={{
                  color: 'var(--fg-0)', fontWeight: 500,
                  overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap',
                  flex: 1, minWidth: 0,
                }}>{v.name}</span>
                <span style={{ fontSize: 9.5, color: 'var(--fg-3)', textTransform: 'uppercase', letterSpacing: 0.5 }}>
                  {items.length} {tr('inst.29645b')}
                </span>
              </>
            );
            return (
              <RowActionMenu
                anchorEl={state.menuFor.anchorEl}
                header={header}
                items={items}
                columns={1}
                width={220}
                onClose={() => { state.menuFor = null; render(); }}
                onAction={(id) => {
                  state.menuFor = null;
                  render();
                  switch (id) {
                    case 'view-ipv6':   openIpv6ListModal(v); break;
                    case 'add-ipv6':    openAddIpv6Modal(v); break;
                    case 'copy-subnet': copyText(v.subnetId, ' Subnet ID'); break;
                    case 'copy-vnic':   copyText(v.vnicId, ' VNIC ID'); break;
                    case 'delete':      openDeleteVnicModal(v); break;
                  }
                }}
              />
            );
          })()}
        </div>
      ),
      footer: <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.b15d91')}</Button>,
    });
  };
  render();
  loadVnics();
}

function openQuickDDModal(shell, inst) {
  const DD_OS_OPTIONS = [
    { group: 'Alpine', items: [
      { value: 'alpine|3.19', label: 'Alpine 3.19' },
      { value: 'alpine|3.20', label: 'Alpine 3.20' },
      { value: 'alpine|3.21', label: 'Alpine 3.21' },
      { value: 'alpine|3.22', label: 'Alpine 3.22' },
    ] },
    { group: 'Debian', items: [
      { value: 'debian|9', label: 'Debian 9' },
      { value: 'debian|10', label: 'Debian 10' },
      { value: 'debian|11', label: 'Debian 11' },
      { value: 'debian|12', label: 'Debian 12' },
      { value: 'debian|13', label: 'Debian 13' },
    ] },
    { group: 'Ubuntu', items: [
      { value: 'ubuntu|16.04', label: 'Ubuntu 16.04' },
      { value: 'ubuntu|18.04', label: 'Ubuntu 18.04' },
      { value: 'ubuntu|20.04', label: 'Ubuntu 20.04' },
      { value: 'ubuntu|22.04', label: 'Ubuntu 22.04' },
      { value: 'ubuntu|24.04', label: 'Ubuntu 24.04' },
      { value: 'ubuntu|25.10', label: 'Ubuntu 25.10' },
    ] },
    { group: 'RHEL', items: [
      { value: 'centos|9', label: 'CentOS 9' },
      { value: 'centos|10', label: 'CentOS 10' },
      { value: 'rocky|8', label: 'Rocky 8' },
      { value: 'rocky|9', label: 'Rocky 9' },
      { value: 'rocky|10', label: 'Rocky 10' },
      { value: 'almalinux|8', label: 'AlmaLinux 8' },
      { value: 'almalinux|9', label: 'AlmaLinux 9' },
      { value: 'almalinux|10', label: 'AlmaLinux 10' },
      { value: 'oracle|8', label: 'Oracle 8' },
      { value: 'oracle|9', label: 'Oracle 9' },
      { value: 'oracle|10', label: 'Oracle 10' },
      { value: 'fedora|41', label: 'Fedora 41' },
      { value: 'fedora|42', label: 'Fedora 42' },
    ] },
    { group: 'Other', items: [
      { value: 'anolis|7', label: 'Anolis 7' },
      { value: 'anolis|8', label: 'Anolis 8' },
      { value: 'anolis|23', label: 'Anolis 23' },
      { value: 'opencloudos|8', label: 'OpenCloudOS 8' },
      { value: 'opencloudos|9', label: 'OpenCloudOS 9' },
      { value: 'openeuler|20.03', label: 'OpenEuler 20.03' },
      { value: 'openeuler|22.03', label: 'OpenEuler 22.03' },
      { value: 'openeuler|24.03', label: 'OpenEuler 24.03' },
      { value: 'openeuler|25.09', label: 'OpenEuler 25.09' },
      { value: 'opensuse|15.6', label: 'OpenSUSE 15.6' },
      { value: 'opensuse|16.0', label: 'OpenSUSE 16.0' },
      { value: 'opensuse|tumbleweed', label: 'OpenSUSE Tumbleweed' },
      { value: 'nixos|25.05', label: 'NixOS 25.05' },
      { value: 'kali|', label: 'Kali Linux' },
      { value: 'arch|', label: 'Arch Linux' },
      { value: 'gentoo|', label: 'Gentoo' },
      { value: 'aosc|', label: 'AOSC' },
      { value: 'fnos|', label: 'FNOS' },
      { value: 'netboot.xyz|', label: 'Netboot.xyz' },
    ] },
  ];
  const DDBody = () => {
    const [os, setOs] = React.useState('ubuntu|22.04');
    const [pass, setPass] = React.useState('');
    const [showPass, setShowPass] = React.useState(false);
    const [strength, setStrength] = React.useState(0);
    const onPassChange = (v) => {
      setPass(v);
      let s = 0;
      if (v.length >= 8) s++;
      if (/[A-Z]/.test(v) && /[a-z]/.test(v)) s++;
      if (/[0-9]/.test(v)) s++;
      if (/[^A-Za-z0-9]/.test(v)) s++;
      setStrength(s);
    };
    return (
      <div style={{ padding: 20 }}>
        <div style={{
          padding: '10px 12px',
          background: 'var(--danger-soft)',
          border: '1px solid var(--danger)',
          borderRadius: 'var(--radius-sm)',
          fontSize: 11.5, color: 'var(--danger)',
          marginBottom: 14,
        }}>
          <Icon name="alert-triangle" size={12} style={{ marginRight: 6, verticalAlign: 'middle' }} />
          <b>{tr('inst.4ad948')}</b>{tr('inst.d7d101')}
        </div>

        <FormRow label={tr('inst.39a2df')} required>
          <CustomDropdown
            value={os}
            onChange={setOs}
            groups={DD_OS_OPTIONS}
            width="100%"
            height={32}
          />
        </FormRow>

        <FormRow label={tr('inst.67c05e')} hint={tr('inst.d5afa6')} required>
          <div style={{ position: 'relative' }}>
            <input
              type={showPass ? 'text' : 'password'}
              value={pass}
              onChange={e => onPassChange(e.target.value)}
              placeholder={tr('inst.e39ffe')}
              style={{
                width: '100%', padding: '7px 32px 7px 10px',
                background: 'var(--bg-2)', border: '1px solid var(--border)',
                borderRadius: 'var(--radius-sm)',
                color: 'var(--fg-0)',
                fontFamily: 'var(--font-mono)', fontSize: 12,
              }}
            />
            <button
              type="button"
              onClick={() => setShowPass(!showPass)}
              style={{
                position: 'absolute', right: 6, top: '50%', transform: 'translateY(-50%)',
                width: 22, height: 22, borderRadius: 3,
                background: 'transparent', border: 'none',
                color: 'var(--fg-3)', cursor: 'pointer',
                display: 'inline-flex', alignItems: 'center', justifyContent: 'center',
              }}
              title={showPass ? tr('inst.dce537') : tr('inst.4d775d')}
            ><Icon name={showPass ? 'eye-off' : 'eye'} size={12} /></button>
          </div>
          {pass && (
            <div style={{ marginTop: 6, display: 'flex', gap: 4, alignItems: 'center' }}>
              {[1, 2, 3, 4].map(n => (
                <div key={n} style={{
                  flex: 1, height: 3, borderRadius: 2,
                  background: strength >= n
                    ? (strength <= 1 ? 'var(--danger)' : strength <= 2 ? 'var(--orange)' : strength <= 3 ? 'var(--info)' : 'var(--accent)')
                    : 'var(--bg-3)',
                }} />
              ))}
              <span style={{ fontSize: 10, color: 'var(--fg-3)', marginLeft: 4, minWidth: 30 }}>
                {[tr('inst.549077'), tr('inst.549077'), tr('inst.aed1df'), tr('inst.7d0096'), tr('inst.01f3c7')][strength]}
              </span>
            </div>
          )}
        </FormRow>

        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 8 }}>
          <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.625fb2')}</Button>
          <Button variant="danger" size="md" icon="rotate-ccw" disabled={pass.length < 8} onClick={() => {
            shell.closeModal();
            shell.openConfirm({
              title: tr('inst.0430d7'),
              body: <div>{tr('inst.7e189d')} <b>{DD_OS_OPTIONS.flatMap(g => g.items).find(item => item.value === os)?.label || os}</b> {tr('inst.4554c1')} <b className="mono">{inst.name}</b>?<div style={{ marginTop: 6, color: 'var(--danger)' }}>{tr('inst.5e4fb7')} <b>{tr('inst.0957f1')}</b> {tr('inst.555d63')}</div></div>,
              danger: true,
              requireText: inst.name,
              confirmLabel: tr('inst.8ed858'),
              onConfirm: async () => {
                const [osType, osVersion] = String(os).split('|');
                const localId = String(inst.dbId ?? inst.id);
                if (window.ociApi?.stream && typeof AbortController !== 'undefined') {
                  const DDStreamBody = () => {
                    const [logLines, setLogLines] = React.useState([
                      '开始系统重装（SSE 实时日志）…',
                      `实例：${inst.name}`,
                      `目标系统：${osType} ${osVersion || ''}`.trim(),
                    ]);
                    const [running, setRunning] = React.useState(true);
                    const boxRef = React.useRef(null);

                    React.useEffect(() => {
                      const controller = new AbortController();
                      const append = (line) => { if (line) setLogLines(prev => [...prev.slice(-400), line]); };
                      window.ociApi.stream('/oci/instance/quickDD', {
                        method: 'POST', headers: { 'Content-Type': 'application/json' },
                        body: JSON.stringify({ instanceId: localId, osType: osType || '', osVersion: osVersion || '', ddPassword: pass || '' }),
                        signal: controller.signal,
                      }, (event, data) => {
                        if (event === 'log' || event === 'message') append(data);
                        if (event === 'success') {
                          append('✅ ' + (data || '执行成功'));
                          setRunning(false);
                          window.dispatchEvent(new CustomEvent('oci:instances-changed'));
                        }
                        if (event === 'complete') {
                          append('—— ' + (data || '流程结束') + ' ——');
                          setRunning(false);
                          window.dispatchEvent(new CustomEvent('oci:instances-changed'));
                        }
                        if (event === 'error') { append('❌ ' + data); setRunning(false); }
                      }).catch(error => {
                        if (error.name !== 'AbortError') append('❌ 日志连接失败，请检查实例状态后再操作');
                      }).finally(() => setRunning(false));
                      return () => controller.abort();
                    }, []);

                    React.useEffect(() => {
                      if (boxRef.current) boxRef.current.scrollTop = boxRef.current.scrollHeight;
                    }, [logLines]);

                    return (
                      <div style={{ padding: 18 }}>
                        <div ref={boxRef} style={{
                          background: 'var(--surface-code)', border: '1px solid var(--border-strong)',
                          borderRadius: 6, padding: 14, fontFamily: 'var(--font-mono)', fontSize: 11.5,
                          color: 'var(--success)', minHeight: 260, maxHeight: 400, overflow: 'auto', lineHeight: 1.65,
                        }}>
                          {logLines.map((line, idx) => (
                            <div key={idx} style={{ whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{line}</div>
                          ))}
                        </div>
                        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginTop: 12 }}>
                          <span style={{ fontSize: 11.5, color: 'var(--fg-2)' }}>
                            {running ? '重装执行中，请勿关闭窗口…' : '重装日志流已结束'}
                          </span>
                          <Button variant="outline" size="sm" onClick={shell.closeModal}>关闭</Button>
                        </div>
                      </div>
                    );
                  };
                  shell.openModal({
                    title: `系统重装日志 · ${inst.name}`,
                    subtitle: <span className="mono">{osType} {osVersion || ''}</span>,
                    icon: 'terminal',
                    iconColor: 'var(--orange)',
                    size: 'lg',
                    body: <DDStreamBody />,
                  });
                  return;
                }
                try {
                  const j = await window.ociServices.instance.quickDD2({
                    instanceId: localId,
                    osType,
                    osVersion,
                    ddPassword: pass,
                  });
                  if (!j?.success) throw new Error(j?.message || tr('inst.dee043'));
                  shell.showToast(tr('inst.447219').replace('{0}',os).replace('{1}',inst.name), { kind: 'warn' });
                  window.dispatchEvent(new CustomEvent('oci:instances-changed'));
                } catch (e) { shell.showToast(tr('inst.14b567').replace('{0}',e.message || e), { kind: 'error' }); }
              },
            });
          }}>{tr('inst.0430d7')}</Button>
        </div>
      </div>
    );
  };
  shell.openModal({
    title: tr('inst.d797c4'),
    subtitle: <span className="mono">{inst.name}</span>,
    icon: 'rotate-ccw', iconColor: 'var(--orange)',
    size: 'md',
    body: <DDBody />,
  });
}

// #9 终止实例 — machine.temIns / 二次确认+验证码
function openTerminateInstanceModal(shell, inst) {
  const TermBody = () => {
    const [step, setStep] = React.useState(1);
    const [code, setCode] = React.useState('');
    const [sending, setSending] = React.useState(false);
    const [terminating, setTerminating] = React.useState(false);
    const sendCode = async () => {
      setSending(true);
      try {
        const j = await window.ociServices.instance.sendVerificationCode({ instanceId: String(inst.dbId ?? inst.id) });
        if (!j?.success) throw new Error(j?.message || tr('inst.152bbc'));
        shell.showToast(j.message || tr('inst.4d7fb5'), { kind: 'info' });
        setStep(2);
      } catch (e) {
        shell.showToast(tr('inst.7493b7').replace('{0}',e.message || e), { kind: 'error' });
      } finally { setSending(false); }
    };
    const terminate = async () => {
      setTerminating(true);
      try {
        const j = await window.ociServices.instance.terminate({ instanceId: String(inst.dbId ?? inst.id), verificationCode: code });
        if (!j?.success) throw new Error(j?.message || tr('inst.3bfa70'));
        shell.closeModal();
        shell.showToast(j.message || tr('inst.b4d905').replace('{0}',inst.name), { kind: 'warn' });
        try { window.dispatchEvent(new CustomEvent('oci:instances-changed')); } catch {}
      } catch (e) {
        shell.showToast(tr('inst.2b2379').replace('{0}',e.message || e), { kind: 'error' });
      } finally { setTerminating(false); }
    };
    return (
      <div style={{ padding: 20 }}>
        <div style={{
          padding: '10px 12px',
          background: 'var(--danger-soft)',
          border: '1px solid var(--danger)',
          borderRadius: 'var(--radius-sm)',
          fontSize: 12, color: 'var(--danger)',
          marginBottom: 14,
        }}>
          <Icon name="alert-triangle" size={13} style={{ marginRight: 6, verticalAlign: 'middle' }} />
          <b>{tr('inst.815040')}</b>{tr('inst.2ee93f')} <b className="mono">{inst.name}</b>{tr('inst.4419e7')} <b>{tr('inst.f6d148')}</b>。
        </div>
        {step === 1 ? (
          <div>
            <div style={{ color: 'var(--fg-2)', fontSize: 12, lineHeight: 1.7, marginBottom: 14 }}>
              {tr('inst.622df5')}
            </div>
            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
              <Button variant="ghost" size="md" onClick={shell.closeModal}>{tr('inst.625fb2')}</Button>
              <Button variant="danger" size="md" icon="send" loading={sending} onClick={sendCode}>{tr('inst.1f1858')}</Button>
            </div>
          </div>
        ) : (
          <div>
            <FormRow label={tr('inst.983f59')} hint={<span>{tr('inst.ea82cf')}</span>} required>
              <input
                type="text"
                value={code}
                onChange={e => setCode(e.target.value.replace(/[^0-9]/g, '').slice(0, 6))}
                placeholder={tr('inst.a87595')}
                style={{
                  width: '100%', padding: '9px 12px',
                  background: 'var(--bg-2)', border: '1px solid var(--border)',
                  borderRadius: 'var(--radius-sm)',
                  color: 'var(--fg-0)',
                  fontFamily: 'var(--font-mono)', fontSize: 16, letterSpacing: 6, textAlign: 'center',
                }}
              />
            </FormRow>
            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 8 }}>
              <Button variant="ghost" size="md" onClick={() => setStep(1)}>{tr('inst.eeb690')}</Button>
              <Button variant="outline" size="md" loading={sending} onClick={sendCode}>{tr('inst.89b213')}</Button>
              <Button variant="danger" size="md" icon="x-square" loading={terminating} disabled={code.length !== 6} onClick={terminate}>{tr('inst.b6a048')}</Button>
            </div>
          </div>
        )}
      </div>
    );
  };
  shell.openModal({
    title: tr('inst.8d33c6'),
    subtitle: <span className="mono">{inst.name}</span>,
    icon: 'x-square', iconColor: 'var(--danger)',
    size: 'md',
    body: <TermBody />,
  });
}

Object.assign(window, {
  useInstanceDetailDrawer, useVncModal, openSshConfigModal, openSshTerminalModal, useReinstallModal, useSnapshotModal,
  InstanceRowActionMenu, makeInstanceActionRunner,
  // 供其它页面直接触发(如实例主列表页需要相同菜单)
  openUpdateRemarkModal, openUpdateNameModal, openUpdateConfigModal,
  openUpdateBootVolumeModal, openUpdateVpuModal,
  openChangeIpModal, openManageIpv6Modal, openQuickDDModal,
  openTerminateInstanceModal,
  openNetworkManageModal,
});
