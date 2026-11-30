// OCI Run Command 云端免 SSH 远程命令执行弹窗组件
// 严格使用语义化 CSS 变量，全面适配 Claude / 经典 × 深浅色四套主题，完整接入 i18n。

function RunCommandPanel({ inst, shell }) {
  const { t: tr } = useT();
  const instanceKey = String(inst?.dbId ?? inst?.id ?? inst?.instanceId ?? '');

  const PRESETS = [
    { label: tr('rc.presetUptime'), name: 'check-uptime', script: 'uptime && free -h' },
    { label: tr('rc.presetDisk'), name: 'check-disk', script: 'df -h' },
    { label: tr('rc.presetPorts'), name: 'check-ports', script: 'ss -tulpn || netstat -tulpn' },
    { label: tr('rc.presetJournal'), name: 'tail-journal', script: 'journalctl -n 40 --no-pager' },
    { label: tr('rc.presetAgent'), name: 'check-agent', script: 'systemctl status oracle-cloud-agent --no-pager' },
  ];

  const [loading, setLoading] = React.useState(true);
  const [errorMsg, setErrorMsg] = React.useState('');
  const [canExecute, setCanExecute] = React.useState(true);
  const [executions, setExecutions] = React.useState([]);
  const [selectedId, setSelectedId] = React.useState('');
  const [detail, setDetail] = React.useState(null);
  const [detailLoading, setDetailLoading] = React.useState(false);

  const [displayName, setDisplayName] = React.useState('quick-check');
  const [timeoutSeconds, setTimeoutSeconds] = React.useState(120);
  const [scriptText, setScriptText] = React.useState('uptime && free -h');
  const [submitting, setSubmitting] = React.useState(false);
  const [cancelling, setCancelling] = React.useState(false);

  const pollTimerRef = React.useRef(null);

  const unwrap = (json, fallback) => {
    if (json && json.success === false) throw new Error(json.message || json.msg || fallback);
    return json && 'data' in json ? json.data : json;
  };

  const isRunningState = (st) => {
    const s = String(st || '').toUpperCase();
    return s === 'ACCEPTED' || s === 'IN_PROGRESS';
  };

  const loadDetail = React.useCallback(async (cmdId, silent = false) => {
    if (!instanceKey || !cmdId) return null;
    if (!silent) setDetailLoading(true);
    try {
      const json = await window.ociServices.runCommand.execution({ instanceId: instanceKey, commandId: cmdId });
      const data = unwrap(json, tr('rc.queryOutputFail'));
      setDetail(data);
      setExecutions(prev => prev.map(item => (item.commandId === cmdId ? { ...item, ...data } : item)));
      return data;
    } catch (e) {
      if (!silent) shell.showToast(e.message || tr('rc.queryOutputFail'), { kind: 'error' });
      return null;
    } finally {
      if (!silent) setDetailLoading(false);
    }
  }, [instanceKey, shell, tr]);

  const loadExecutions = React.useCallback(async (autoSelectId = '') => {
    if (!instanceKey) return;
    setLoading(true);
    setErrorMsg('');
    try {
      const json = await window.ociServices.runCommand.executions({ instanceId: instanceKey, limit: 20 });
      const data = unwrap(json, tr('rc.queryHistoryFail'));
      setCanExecute(data?.canExecute !== false);
      const list = (data && data.executions) || [];
      setExecutions(list);
      const target = autoSelectId || selectedId || (list[0] && list[0].commandId) || '';
      if (target) {
        setSelectedId(target);
        loadDetail(target, true);
      } else {
        setDetail(null);
      }
    } catch (e) {
      setErrorMsg(e.message || tr('rc.queryHistoryFail'));
    } finally {
      setLoading(false);
    }
  }, [instanceKey, selectedId, loadDetail, tr]);

  React.useEffect(() => {
    loadExecutions();
    return () => {
      if (pollTimerRef.current) clearInterval(pollTimerRef.current);
    };
  }, [instanceKey]);

  // 自动轮询进行中的命令结果
  React.useEffect(() => {
    if (pollTimerRef.current) {
      clearInterval(pollTimerRef.current);
      pollTimerRef.current = null;
    }
    if (!selectedId || !detail || !isRunningState(detail.lifecycleState)) return;
    pollTimerRef.current = setInterval(() => {
      loadDetail(selectedId, true);
    }, 2500);
    return () => {
      if (pollTimerRef.current) {
        clearInterval(pollTimerRef.current);
        pollTimerRef.current = null;
      }
    };
  }, [selectedId, detail?.lifecycleState, loadDetail]);

  const handleExecute = async () => {
    if (!scriptText.trim() || submitting) return;
    setSubmitting(true);
    try {
      const json = await window.ociServices.runCommand.execute({
        instanceId: instanceKey,
        displayName: displayName.trim() || undefined,
        scriptText,
        timeoutSeconds: Number(timeoutSeconds) || 120,
      });
      const created = unwrap(json, tr('rc.execFail'));
      shell.showToast(tr('rc.execSuccess'), { kind: 'success' });
      const newCmdId = created && created.commandId ? created.commandId : '';
      if (newCmdId) {
        setSelectedId(newCmdId);
        setDetail({
          commandId: newCmdId,
          displayName: created.displayName || displayName,
          lifecycleState: 'ACCEPTED',
          deliveryState: 'VISIBLE',
          timeCreated: created.timeCreated || '',
          exitCode: null,
          outputText: '',
        });
      }
      await loadExecutions(newCmdId);
    } catch (e) {
      shell.showToast(e.message || tr('rc.execFail'), { kind: 'error' });
    } finally {
      setSubmitting(false);
    }
  };

  const handleCancel = async () => {
    if (!selectedId || cancelling) return;
    setCancelling(true);
    try {
      const json = await window.ociServices.runCommand.cancel({ instanceId: instanceKey, commandId: selectedId });
      unwrap(json, tr('rc.cancelFail'));
      shell.showToast(tr('rc.cancelSuccess'), { kind: 'success' });
      await loadDetail(selectedId, true);
    } catch (e) {
      shell.showToast(e.message || tr('rc.cancelFail'), { kind: 'error' });
    } finally {
      setCancelling(false);
    }
  };

  const badgeTone = (st) => {
    const s = String(st || '').toUpperCase();
    if (s === 'SUCCEEDED') return { bg: 'var(--success-soft)', fg: 'var(--success)' };
    if (s === 'FAILED' || s === 'TIMED_OUT' || s === 'CANCELED') return { bg: 'var(--danger-soft)', fg: 'var(--danger)' };
    return { bg: 'var(--info-soft)', fg: 'var(--info)' };
  };

  return (
    <div style={{ padding: 18, display: 'flex', flexDirection: 'column', gap: 14 }}>
      <div style={{
        padding: '9px 12px', borderRadius: 6,
        background: 'var(--info-soft)', border: '1px solid var(--info)',
        fontSize: 11.5, color: 'var(--fg-1)',
      }}>
        {tr('rc.banner')}
      </div>

      {errorMsg && (
        <div style={{
          padding: '8px 12px', borderRadius: 6,
          background: 'var(--danger-soft)', color: 'var(--danger)', fontSize: 12,
        }}>
          {errorMsg}
        </div>
      )}

      {/* 下发命令表单 */}
      <div style={{
        padding: 12, borderRadius: 8, background: 'var(--bg-2)', border: '1px solid var(--border)',
        display: 'flex', flexDirection: 'column', gap: 10,
      }}>
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 8 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
            <span style={{ fontSize: 11, color: 'var(--fg-3)', fontWeight: 600 }}>{tr('rc.presetsLabel')}</span>
            {PRESETS.map((p, idx) => (
              <button
                key={idx}
                type="button"
                onClick={() => { setDisplayName(p.name); setScriptText(p.script); }}
                style={{
                  padding: '3px 8px', borderRadius: 999, fontSize: 11, cursor: 'pointer', fontFamily: 'inherit',
                  background: 'var(--bg-1)', border: '1px solid var(--border)', color: 'var(--fg-1)',
                }}
              >
                {p.label}
              </button>
            ))}
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <input
              value={displayName}
              onChange={e => setDisplayName(e.target.value)}
              placeholder={tr('rc.taskNamePh')}
              style={{
                height: 28, width: 130, padding: '0 8px', borderRadius: 6,
                border: '1px solid var(--border)', background: 'var(--bg-1)', color: 'var(--fg-0)', fontSize: 11.5,
              }}
            />
            <input
              type="number"
              min={10}
              max={3600}
              value={timeoutSeconds}
              onChange={e => setTimeoutSeconds(Number(e.target.value) || 120)}
              title={tr('rc.timeoutTitle')}
              style={{
                height: 28, width: 76, padding: '0 8px', borderRadius: 6,
                border: '1px solid var(--border)', background: 'var(--bg-1)', color: 'var(--fg-0)', fontSize: 11.5,
              }}
            />
            <span style={{ fontSize: 11, color: 'var(--fg-3)' }}>{tr('rc.secondsUnit')}</span>
          </div>
        </div>

        <textarea
          rows={4}
          value={scriptText}
          onChange={e => setScriptText(e.target.value)}
          placeholder="#!/bin/bash&#10;uptime && df -h"
          style={{
            width: '100%', padding: '9px 10px', borderRadius: 6,
            background: 'var(--surface-code)', color: 'var(--on-dark)',
            border: '1px solid var(--border-strong)',
            fontFamily: 'var(--font-mono)', fontSize: 12, resize: 'vertical',
          }}
        />

        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
          <span style={{ fontSize: 11, color: 'var(--fg-3)' }}>
            {canExecute ? tr('rc.bashHint') : tr('rc.readOnlyHint')}
          </span>
          <div style={{ display: 'flex', gap: 8 }}>
            <Button size="xs" variant="outline" icon="refresh-cw" loading={loading} onClick={() => loadExecutions()}>
              {tr('rc.refreshHistory')}
            </Button>
            <Button size="xs" variant="primary" icon="play" loading={submitting} disabled={!canExecute || !scriptText.trim()} onClick={handleExecute}>
              {tr('rc.executeBtn')}
            </Button>
          </div>
        </div>
      </div>

      {/* 历史列表 + 输出终端 */}
      <div style={{ display: 'flex', gap: 12, minHeight: 250, maxHeight: 320 }}>
        <div style={{
          width: 240, flexShrink: 0, overflowY: 'auto',
          border: '1px solid var(--border)', borderRadius: 8, background: 'var(--bg-2)',
          padding: 6, display: 'flex', flexDirection: 'column', gap: 5,
        }}>
          {executions.length === 0 ? (
            <div style={{ padding: 24, textAlign: 'center', fontSize: 11.5, color: 'var(--fg-3)' }}>
              {loading ? tr('rc.loadingHistory') : tr('rc.emptyHistory')}
            </div>
          ) : executions.map(item => {
            const active = item.commandId === selectedId;
            const tone = badgeTone(item.lifecycleState);
            return (
              <button
                key={item.commandId}
                type="button"
                onClick={() => { setSelectedId(item.commandId); loadDetail(item.commandId); }}
                style={{
                  textAlign: 'left', padding: '8px 9px', borderRadius: 6, cursor: 'pointer', fontFamily: 'inherit',
                  background: active ? 'var(--accent-soft)' : 'var(--bg-1)',
                  border: `1px solid ${active ? 'var(--accent)' : 'var(--border)'}`,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 4 }}>
                  <span style={{
                    fontSize: 11.5, fontWeight: 600, color: active ? 'var(--accent)' : 'var(--fg-0)',
                    overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap',
                  }}>
                    {item.displayName || 'unnamed'}
                  </span>
                  <span style={{ fontSize: 9.5, padding: '1px 5px', borderRadius: 999, background: tone.bg, color: tone.fg, fontWeight: 600 }}>
                    {item.lifecycleState || 'UNKNOWN'}
                  </span>
                </div>
                <div className="num" style={{ fontSize: 10.5, color: 'var(--fg-3)', marginTop: 3 }}>
                  {item.timeCreated || '—'}
                </div>
              </button>
            );
          })}
        </div>

        <div style={{
          flex: 1, minWidth: 0, display: 'flex', flexDirection: 'column',
          border: '1px solid var(--border)', borderRadius: 8, background: 'var(--bg-2)', overflow: 'hidden',
        }}>
          <div style={{
            padding: '8px 12px', borderBottom: '1px solid var(--border)',
            display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8,
          }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: 8, minWidth: 0 }}>
              <span className="mono" style={{ fontSize: 12, fontWeight: 600, color: 'var(--fg-0)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                {detail?.displayName || tr('rc.outputPreview')}
              </span>
              {detail?.exitCode != null && (
                <span className="mono" style={{
                  fontSize: 10.5, padding: '1px 6px', borderRadius: 999, fontWeight: 600,
                  background: detail.exitCode === 0 ? 'var(--success-soft)' : 'var(--danger-soft)',
                  color: detail.exitCode === 0 ? 'var(--success)' : 'var(--danger)',
                }}>
                  exit={detail.exitCode}
                </span>
              )}
              {detailLoading && <span style={{ fontSize: 11, color: 'var(--fg-3)' }}>{tr('rc.loading')}</span>}
            </div>
            <div style={{ display: 'flex', gap: 6 }}>
              {detail && isRunningState(detail.lifecycleState) && canExecute && (
                <Button size="xs" variant="danger" loading={cancelling} onClick={handleCancel}>{tr('rc.cancelTask')}</Button>
              )}
              {detail?.outputText && (
                <Button size="xs" variant="outline" icon="copy" onClick={async () => {
                  try {
                    await navigator.clipboard.writeText(detail.outputText);
                    shell.showToast(tr('rc.copiedOutput'), { kind: 'success' });
                  } catch (_) {}
                }}>{tr('rc.copyOutput')}</Button>
              )}
            </div>
          </div>
          <pre className="mono" style={{
            flex: 1, margin: 0, padding: 12, overflow: 'auto',
            background: 'var(--surface-code)', color: 'var(--on-dark)',
            fontSize: 11.5, lineHeight: 1.55, whiteSpace: 'pre-wrap', wordBreak: 'break-word',
          }}>
            {detail
              ? (detail.outputText || (isRunningState(detail.lifecycleState) ? tr('rc.runningOutputHint') : (detail.message || tr('rc.noOutput'))))
              : tr('rc.selectOrRunHint')}
          </pre>
        </div>
      </div>
    </div>
  );
}

window.openRunCommandModal = function openRunCommandModal(shell, inst) {
  if (!shell || !inst) return;
  shell.openModal({
    title: tr('rc.modalTitle'),
    subtitle: `${inst.name || inst.displayName || ''} (${inst.instanceId || inst.id || ''})`,
    icon: 'terminal',
    iconColor: 'var(--cyan)',
    size: 'xl',
    body: <RunCommandPanel inst={inst} shell={shell} />,
    footer: (
      <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
        <Button variant="outline" onClick={() => shell.closeModal()}>{tr('rc.close')}</Button>
      </div>
    ),
  });
};
