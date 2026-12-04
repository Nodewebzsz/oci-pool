// OCI-POOL Manager v2 — Main app
const { useState: useStateA, useEffect: useEffectA } = React;

const ACCENT_PRESETS = {
  coral:  { ...window.ociAppearance.ACCENTS.coral, name: 'Claude Coral', nameEn: 'Claude Coral' },
  green:  { ...window.ociAppearance.ACCENTS.green, name: tr('app.d1425a'), nameEn: 'Vitality Green' },
  cyan:   { ...window.ociAppearance.ACCENTS.cyan, name: tr('app.963895'), nameEn: 'Ocean Cyan' },
  violet: { ...window.ociAppearance.ACCENTS.violet, name: tr('app.eef286'), nameEn: 'Violet' },
  orange: { ...window.ociAppearance.ACCENTS.orange, name: tr('app.d47a64'), nameEn: 'Amber' },
  blue:   { ...window.ociAppearance.ACCENTS.blue, name: tr('app.91345d'), nameEn: 'Classic Blue' },
};
// 挂 window · Topbar 里的强调色切换器要用
window.ACCENT_PRESETS = ACCENT_PRESETS;
const accentColorOf = window.ociAppearance.accentColor;
window.getAccentColor = accentColorOf;

function App() {
  return (
    <LangProvider>
      <ShellProvider>
        <AppInner />
      </ShellProvider>
    </LangProvider>);

}

function useTabletLayout() {
  const query = '(min-width: 768px) and (max-width: 1199px)';
  const [matches, setMatches] = useStateA(() => window.matchMedia(query).matches);

  useEffectA(() => {
    const media = window.matchMedia(query);
    const update = () => setMatches(media.matches);
    update();
    if (media.addEventListener) media.addEventListener('change', update);
    else media.addListener(update);
    return () => {
      if (media.removeEventListener) media.removeEventListener('change', update);
      else media.removeListener(update);
    };
  }, []);

  return matches;
}

// 品牌欢迎过渡页 · authState === 'checking' 时渲染，严格对齐 Stitch 01c 桌面端垂直中轴终稿。
// 若用户已勾选 30 天记住登录（存在有效 ocip_remember_meta），呈现完整欢迎语、实时延迟端点胶囊与逃生切换入口。
function BrandLoading({ rememberMeta, phase = 'checking', latencyMs = null, appVersion = '', design = 'claude', onEscape }) {
  const { t: tr } = useT();
  const isClassic = design === 'classic';
  const isRemembered = Boolean(rememberMeta);
  const maskedUser = window.ociRememberMeta
    ? window.ociRememberMeta.maskUsername(rememberMeta?.username)
    : 'a***n';
  const cleanVersion = String(appVersion || '').replace(/^[vV]-?/, '').trim();
  const originLabel = (typeof window !== 'undefined' && window.location && window.location.origin)
    ? window.location.origin
    : '';
  const latencyLabel = latencyMs != null
    ? `${latencyMs}ms`
    : (typeof window !== 'undefined' && window.location?.protocol === 'https:' ? 'HTTPS' : 'HTTP');
  const statusText = isRemembered
    ? (phase === 'prewarming' ? tr('restore.prewarmingStatus') : tr('restore.checkingStatus'))
    : tr('restore.standardChecking');

  // 对齐官方 PoolBrandMark 与 Stitch 01c 终稿色板
  const markBg = isClassic ? '#0d1216' : '#26231f';
  const markBorder = isClassic
    ? 'color-mix(in srgb, var(--accent) 32%, transparent)'
    : 'rgba(250, 249, 245, 0.16)';
  const markCloud = isClassic ? '#e6edf3' : '#faf9f5';
  const markShadow = isClassic
    ? '0 20px 44px rgba(0, 0, 0, 0.56), 0 0 28px color-mix(in srgb, var(--accent) 14%, transparent)'
    : '0 18px 40px rgba(38, 35, 31, 0.14), 0 6px 14px rgba(38, 35, 31, 0.08)';

  return (
    <div
      role="status"
      aria-live="polite"
      aria-label={statusText}
      style={{
        position: 'relative',
        minHeight: '100vh',
        overflow: 'hidden',
        background: 'var(--bg-0)',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: '24px',
      }}
    >
      <style>{`
        @keyframes ocip-load-fade { from { opacity: 0; transform: translateY(10px); } to { opacity: 1; transform: translateY(-8px); } }
        @keyframes ocip-ring-inner { 0%, 100% { transform: scale(1); opacity: 0.32; } 50% { transform: scale(1.025); opacity: 0.45; } }
        @keyframes ocip-ring-outer { 0%, 100% { transform: scale(1); opacity: 0.13; } 50% { transform: scale(1.035); opacity: 0.22; } }
        @keyframes ocip-load-bar { 0% { left: -34%; width: 38%; } 50% { width: 58%; } 100% { left: 112%; width: 38%; } }
        .ocip-restore-escape:hover { color: var(--fg-0) !important; }
        .ocip-restore-escape:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: 6px; }
        @media (prefers-reduced-motion: reduce) {
          .ocip-restore-ring-inner, .ocip-restore-ring-outer, .ocip-restore-bar, .ocip-restore-axis { animation: none !important; }
        }
      `}</style>

      {/* 柔和环境光晕 */}
      <div aria-hidden="true" style={{
        position: 'absolute', inset: 0, pointerEvents: 'none',
        backgroundImage: `radial-gradient(circle at 20% 22%, color-mix(in srgb, var(--accent) 14%, transparent), transparent 42%),
          radial-gradient(circle at 80% 78%, color-mix(in srgb, var(--cyan) 8%, transparent), transparent 42%),
          radial-gradient(circle at 50% 48%, color-mix(in srgb, var(--accent) 6%, transparent), transparent 56%)`,
      }} />

      {/* 极淡中心径向消散微网格（边缘纯净留白） */}
      <div aria-hidden="true" style={{
        position: 'absolute', inset: 0, pointerEvents: 'none', opacity: 0.35,
        backgroundImage: `linear-gradient(to right, color-mix(in srgb, var(--fg-3) 14%, transparent) 1px, transparent 1px),
          linear-gradient(to bottom, color-mix(in srgb, var(--fg-3) 14%, transparent) 1px, transparent 1px)`,
        backgroundSize: '46px 46px',
        maskImage: 'radial-gradient(circle at 50% 47%, black 0%, transparent 54%)',
        WebkitMaskImage: 'radial-gradient(circle at 50% 47%, black 0%, transparent 54%)',
      }} />

      {/* 居中品牌垂直中轴区 */}
      <div className="ocip-restore-axis" style={{
        position: 'relative', zIndex: 1,
        display: 'flex', flexDirection: 'column', alignItems: 'center', textAlign: 'center',
        transform: 'translateY(-8px)',
        animation: 'ocip-load-fade 380ms cubic-bezier(0.22, 1, 0.36, 1) both',
      }}>
        {/* 92×92 官方 PoolBrandMark + 柔和双圈同心环 */}
        <div style={{ position: 'relative', width: 92, height: 92, display: 'flex', alignItems: 'center', justifyContent: 'center' }}>
          <div aria-hidden="true" className="ocip-restore-ring-outer" style={{
            position: 'absolute', inset: -19, borderRadius: 40,
            border: '1px solid var(--accent)', opacity: 0.13, pointerEvents: 'none',
            animation: 'ocip-ring-outer 3.6s ease-in-out infinite',
          }} />
          <div aria-hidden="true" className="ocip-restore-ring-inner" style={{
            position: 'absolute', inset: -9, borderRadius: 32,
            border: '1.25px solid var(--accent)', opacity: 0.32, pointerEvents: 'none',
            animation: 'ocip-ring-inner 3.6s ease-in-out infinite',
          }} />
          <div style={{
            position: 'relative', width: 92, height: 92, borderRadius: 26,
            boxShadow: markShadow, display: 'flex', alignItems: 'center', justifyContent: 'center',
          }}>
            <svg width="92" height="92" viewBox="0 0 64 64" fill="none" role="img" aria-label={tr('brand.name')} style={{ display: 'block' }}>
              <rect x="1" y="1" width="62" height="62" rx="17" fill={markBg} stroke={markBorder} strokeWidth="1.6" />
              <g fill="none" strokeWidth="3.6" strokeLinecap="round" strokeLinejoin="round">
                <path d="M20 44h-2a9 9 0 0 1-1-17.94A14 14 0 0 1 44 24a10 10 0 0 1 2 19.8h-2" stroke={markCloud} />
                <path d="m32 30 11 6-11 6-11-6Z" fill="var(--accent)" />
                <path d="m22 42 10 5.5L42 42m-20 7 10 5.5L42 49" stroke="var(--accent)" />
              </g>
            </svg>
          </div>
        </div>

        {/* 绝对居中品牌主标题 */}
        <div style={{
          marginTop: 24, fontSize: 28, fontWeight: 700, letterSpacing: 2, lineHeight: 1.2,
          color: 'var(--fg-0)', fontFamily: 'var(--font-serif)', whiteSpace: 'nowrap',
        }}>
          {tr('brand.name')}
        </div>

        {/* 单行个性化欢迎副标题 */}
        <div style={{
          marginTop: 8, fontSize: 13.5, fontWeight: 500, letterSpacing: 0.5, lineHeight: 1.45,
          color: 'var(--fg-2)', fontFamily: 'var(--font-sans)', whiteSpace: 'nowrap',
          maxWidth: 'calc(100vw - 48px)', overflow: 'hidden', textOverflow: 'ellipsis',
        }}>
          {isRemembered ? (
            <>
              {tr('restore.welcomePrefix')}
              <strong style={{ fontWeight: 600, color: 'var(--fg-0)' }}>{maskedUser}</strong>
              {tr('restore.subtitleSuffix')}
            </>
          ) : tr('brand.tagline')}
        </div>

        {/* 200×3px 纤细对称流光进度条 */}
        <div style={{
          width: 200, height: 3, borderRadius: 999, marginTop: 24,
          background: 'var(--border)', overflow: 'hidden', position: 'relative',
        }}>
          <div className="ocip-restore-bar" style={{
            position: 'absolute', top: 0, left: 0, width: '58%', height: '100%', borderRadius: 999,
            background: 'var(--accent)',
            animation: 'ocip-load-bar 1.5s ease-in-out infinite',
          }} />
        </div>

        {/* 单行等宽实时状态说明 */}
        <div style={{
          marginTop: 15, fontSize: 12, fontWeight: 500, letterSpacing: 0.35, color: 'var(--fg-3)',
          fontFamily: 'var(--font-mono)', whiteSpace: 'nowrap',
          maxWidth: 'calc(100vw - 48px)', overflow: 'hidden', textOverflow: 'ellipsis',
        }}>
          {statusText}
        </div>

        {/* 单枚水平合一轻量端点与逃生胶囊（30 天免登态展示，强制不折行） */}
        {isRemembered && (
          <div style={{
            marginTop: 28, height: 36, padding: '0 16px', borderRadius: 999,
            background: 'var(--bg-1)', border: '1px solid var(--border)',
            boxShadow: 'var(--shadow-sm)',
            display: 'inline-flex', alignItems: 'center', gap: 12,
            whiteSpace: 'nowrap', maxWidth: 'calc(100vw - 32px)',
          }}>
            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 8, minWidth: 0, whiteSpace: 'nowrap' }}>
              <span aria-hidden="true" style={{
                width: 7, height: 7, borderRadius: '50%', flexShrink: 0,
                background: 'var(--cyan)',
                boxShadow: '0 0 0 3px color-mix(in srgb, var(--cyan) 16%, transparent)',
              }} />
              <span style={{
                fontFamily: 'var(--font-mono)', fontSize: 12, fontWeight: 600,
                color: 'var(--fg-0)', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis', maxWidth: 260,
              }}>
                {originLabel}
              </span>
              <span style={{
                padding: '2px 7px', borderRadius: 999,
                background: 'var(--success-soft)', color: 'var(--success)',
                fontFamily: 'var(--font-mono)', fontSize: 11, fontWeight: 600, lineHeight: 1.35,
                whiteSpace: 'nowrap', flexShrink: 0,
              }}>
                {latencyLabel}
              </span>
            </span>

            <span aria-hidden="true" style={{ width: 1, height: 13, background: 'var(--border-strong)', flexShrink: 0 }} />

            <button
              type="button"
              className="ocip-restore-escape"
              onClick={onEscape}
              style={{
                background: 'none', border: 0, padding: 0, margin: 0, cursor: 'pointer',
                display: 'inline-flex', alignItems: 'center', gap: 4,
                fontSize: 12, fontWeight: 500, color: 'var(--fg-2)',
                fontFamily: 'var(--font-sans)', whiteSpace: 'nowrap', flexShrink: 0,
              }}
            >
              <span>{tr('restore.switchAction')}</span>
              <span aria-hidden="true" style={{ color: 'var(--accent)', fontSize: 14, lineHeight: 1 }}>›</span>
            </button>
          </div>
        )}
      </div>

      {/* 底部安静单行版本签名 */}
      <div style={{
        position: 'absolute', bottom: 24, left: 0, right: 0, zIndex: 1,
        textAlign: 'center', fontFamily: 'var(--font-mono)', fontSize: 11.5, fontWeight: 500,
        letterSpacing: 0.3, color: 'var(--fg-3)', opacity: 0.78, whiteSpace: 'nowrap',
      }}>
        {isRemembered
          ? `${tr('brand.name')}${cleanVersion ? ` v${cleanVersion}` : ''} · ${tr('restore.footnoteSuffix')}`
          : tr('app.authChecking')}
      </div>
    </div>
  );
}

function AppInner() {
  const { lang, setLang, t: tr } = useT();
  const tk = useTweaks(window.OCI_TWEAK_DEFAULTS);
  const [tweaks, setTweak] = [tk[0], tk[1]];
  const currentAppearance = window.ociAppearance.preferences(tweaks);
  const setDesign = (value) => setTweak(window.ociAppearance.changeDesign(tweaks, value));
  const setAccent = (value) => setTweak(window.ociAppearance.changeAccent(tweaks, value));
  const isTabletLayout = useTabletLayout();
  const [tabletSidebarOpen, setTabletSidebarOpen] = useStateA(false);

  // 后端 sa-token 会话是唯一登录依据；本地存储只保留纯 UI 偏好与非敏感免登展示元数据。
  const [authState, setAuthState] = useStateA('checking');
  const [rememberMeta, setRememberMeta] = useStateA(() => (
    window.ociRememberMeta ? window.ociRememberMeta.read() : null
  ));
  const [restorePhase, setRestorePhase] = useStateA('checking');
  const [restoreLatencyMs, setRestoreLatencyMs] = useStateA(null);
  const [splashVersion, setSplashVersion] = useStateA(() => {
    try { return localStorage.getItem('oci_cached_app_version') || ''; } catch (_) { return ''; }
  });
  const restoreCancelledRef = React.useRef(false);

  const login = React.useCallback(() => {
    setRememberMeta(window.ociRememberMeta ? window.ociRememberMeta.read() : null);
    setAuthState('authenticated');
    // 登录成功后回到登录前想访问的受保护页;没有则回到监控面板
    let target = null;
    try {
      const raw = window.sessionStorage.getItem('ocip-auth-target');
      if (raw) { target = JSON.parse(raw); window.sessionStorage.removeItem('ocip-auth-target'); }
    } catch (e) { /* ignore malformed target */ }
    if (target && target.page && target.page !== 'auth') {
      window.ociRouter.go(target.page, { ...(target.params || {}), ...(target.query || {}) }, { replace: true });
    } else {
      window.ociRouter.go('monitor', {}, { replace: true });
    }
  }, []);
  const logout = React.useCallback(() => {
    restoreCancelledRef.current = true;
    window.__ocipMonitorPrewarm = null;
    if (window.ociRememberMeta) window.ociRememberMeta.clear();
    setRememberMeta(null);
    setAuthState('anonymous');
    window.sessionStorage.removeItem('ocip-auth-target');
    window.ociApi.request('/perform_logout', { method: 'POST' }).catch((error) => {
      console.warn(tr('app.27fc95'), error);
    });
    window.ociRouter.go('auth', {}, { replace: true });
  }, []);
  React.useEffect(() => {
    let active = true;
    restoreCancelledRef.current = false;
    const hadRememberedMeta = Boolean(window.ociRememberMeta && window.ociRememberMeta.read());

    // 若本地尚未缓存版本号，静默探测 /api/version/check 供过渡页底部签名展示
    if (!splashVersion) {
      fetch('/api/version/check').then((r) => r.json()).then((info) => {
        if (!active || !info || !info.currentVersion) return;
        setSplashVersion(info.currentVersion);
        try { localStorage.setItem('oci_cached_app_version', info.currentVersion); } catch (_) {}
      }).catch(() => {});
    }

    // 最小驻留 450ms，避免本地或高速网络下过渡页闪一下即消失
    const MIN_SPLASH_MS = 450;
    const PREWARM_TIMEOUT_MS = 550;
    const started = Date.now();
    const pingStart = (typeof performance !== 'undefined' && performance.now) ? performance.now() : Date.now();

    const finishWithDwell = (nextState) => {
      const wait = Math.max(0, MIN_SPLASH_MS - (Date.now() - started));
      setTimeout(() => {
        if (active && !restoreCancelledRef.current) setAuthState(nextState);
      }, wait);
    };

    const prewarmMonitor = () => {
      const portraitPromise = (
        window.ociServices?.boot?.tenantPortrait
          ? window.ociServices.boot.tenantPortrait()
          : window.ociApi.request('/boot/tenant-portrait')
      ).catch(() => null);
      return Promise.all([
        window.ociApi.request('/boot/dashboard-stats').catch(() => null),
        window.ociApi.request('/boot/stats').catch(() => null),
        window.ociApi.request('/system/openLogs/json').catch(() => null),
        portraitPromise,
      ]).then(([dashboardResponse, metricsResponse, logResponse, portraitResponse]) => {
        if (active && !restoreCancelledRef.current && dashboardResponse?.success && metricsResponse?.success) {
          window.__ocipMonitorPrewarm = {
            ts: Date.now(),
            dashboardResponse,
            metricsResponse,
            logResponse,
            portraitResponse,
          };
        }
      }).catch(() => {});
    };

    window.ociApi.request('/api/userInfo')
      .then(async (response) => {
        if (!active || restoreCancelledRef.current) return;
        const nowPerf = (typeof performance !== 'undefined' && performance.now) ? performance.now() : Date.now();
        setRestoreLatencyMs(Math.max(1, Math.round(nowPerf - pingStart)));

        if (response?.success && response?.code === 200) {
          const remoteUsername = response?.data?.username || response?.username || '';
          if (remoteUsername && window.ociRememberMeta) {
            const updated = window.ociRememberMeta.updateUsername(remoteUsername);
            if (updated) setRememberMeta(updated);
          }
          setRestorePhase('prewarming');
          await Promise.race([
            prewarmMonitor(),
            new Promise((resolve) => setTimeout(resolve, PREWARM_TIMEOUT_MS)),
          ]);
          if (!active || restoreCancelledRef.current) return;
          finishWithDwell('authenticated');
        } else {
          if (hadRememberedMeta) {
            if (window.ociRememberMeta) window.ociRememberMeta.clear();
            setRememberMeta(null);
            try { window.sessionStorage.setItem('ocip-restore-expired-flash', '1'); } catch (_) {}
          }
          finishWithDwell('anonymous');
        }
      })
      .catch((error) => {
        if (!active || restoreCancelledRef.current) return;
        if (hadRememberedMeta) {
          if (error?.status === 401) {
            if (window.ociRememberMeta) window.ociRememberMeta.clear();
            setRememberMeta(null);
            try { window.sessionStorage.setItem('ocip-restore-expired-flash', '1'); } catch (_) {}
          } else {
            try { window.sessionStorage.setItem('ocip-restore-unreachable-flash', '1'); } catch (_) {}
          }
        }
        finishWithDwell('anonymous');
      });
    const onUnauthorized = () => {
      restoreCancelledRef.current = true;
      window.__ocipMonitorPrewarm = null;
      if (hadRememberedMeta) {
        try { window.sessionStorage.setItem('ocip-restore-expired-flash', '1'); } catch (_) {}
      }
      if (window.ociRememberMeta) window.ociRememberMeta.clear();
      setRememberMeta(null);
      setAuthState('anonymous');
    };
    window.addEventListener('ocip:unauthorized', onUnauthorized);
    return () => {
      active = false;
      window.removeEventListener('ocip:unauthorized', onUnauthorized);
    };
  }, []);
  React.useEffect(() => {
    window.__ocipLogout = logout;
    return () => { window.__ocipLogout = null; };
  }, [logout]);

  // 路由状态来源:hash(#/...) → { page, params, query, href }
  const [route, setRoute] = useStateA(() => window.ociRouter.read());
  React.useEffect(() => {
    const un = window.ociRouter.subscribe((next) => {
      setRoute(next);
      // 页面切换时关闭所有浮层,防止上一页面的 modal/drawer 残留到新页面
      if (window.__ocipShell) window.__ocipShell.closeAll();
      // 非法/未知路由统一归一化到 /#/monitor,避免地址栏残留死链
      if (next.invalid) window.ociRouter.go('monitor', {}, { replace: true });
    });
    // 首次挂载时若落在非法路由,同样归一化一次
    if (window.ociRouter.read().invalid) window.ociRouter.go('monitor', {}, { replace: true });
    return un;
  }, []);

  useEffectA(() => {
    setTabletSidebarOpen(false);
  }, [isTabletLayout, route.page]);

  useEffectA(() => {
    if (!isTabletLayout || !tabletSidebarOpen) return;
    const closeOnEscape = (event) => {
      if (event.key === 'Escape') setTabletSidebarOpen(false);
    };
    document.addEventListener('keydown', closeOnEscape);
    return () => document.removeEventListener('keydown', closeOnEscape);
  }, [isTabletLayout, tabletSidebarOpen]);

  // 未登录时访问非 auth 路由 → 记录目标页并回到登录页;登录成功后回到该页
  // 已登录时访问 auth 路由 → 直接去监控面板
  React.useEffect(() => {
    if (authState === 'anonymous' && route.page !== 'auth') {
      window.sessionStorage.setItem('ocip-auth-target', JSON.stringify({
        page: route.page, params: route.params, query: route.query,
      }));
      window.ociRouter.go('auth', {}, { replace: true });
    } else if (authState === 'authenticated' && route.page === 'auth') {
      window.ociRouter.go('monitor', {}, { replace: true });
    }
  }, [authState, route]);

  const page = route.page;
  // 子页面上下文(tenant-detail/grab/resources/traffic/audit/cost/quota/boot-create):从路由参数/查询还原
  const CHILD_PAGE_IDS = ['tenant-detail', 'tenant-grab', 'tenant-resources', 'tenant-traffic', 'tenant-audit', 'tenant-cost', 'tenant-quota', 'tenant-boot-create'];
  const detailCtx = CHILD_PAGE_IDS.includes(page)
    ? {
        tenantId: route.params.tenantDbId,
        regionTenantId: route.params.tenantDbId,
        tab: route.query.tab,
        regionCode: route.query.region,
        ...route.query,
      }
    : null;

  const navigate = (p, ctx) => {
    // 页面切换时关闭所有浮层
    if (window.__ocipShell) window.__ocipShell.closeAll();
    window.ociRouter.go(p, ctx);
  };
  // 更新详情页 tab/region(不切页,只改 hash query,用 replace 避免污染历史)
  const updateDetailCtx = (patch) => {
    window.ociRouter.go(page, { ...route.query, tenantDbId: route.params.tenantDbId, ...patch }, { replace: true });
  };
  // 挂到 window 方便非 React 位置(如租户列表菜单)也能触发跳转
  React.useEffect(() => {
    window.__ocipNavigate = navigate;
    window.__ocipDetailCtx = detailCtx;
    return () => { window.__ocipNavigate = null; };
  }, [detailCtx, navigate]);
  const [now, setNow] = useStateA(() => formatTime(new Date()));
  useEffectA(() => {
    const iv = setInterval(() => setNow(formatTime(new Date())), 1000);
    return () => clearInterval(iv);
  }, []);


  useEffectA(() => {
    const media = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;
    const apply = () => window.ociAppearance.apply(document.documentElement, tweaks, media && media.matches);
    apply();
    if (tweaks.theme === 'system' && media) {
      media.addEventListener && media.addEventListener('change', apply);
      return () => { media.removeEventListener && media.removeEventListener('change', apply); };
    }
  }, [currentAppearance.design, currentAppearance.accent, tweaks.theme]);

  // Icons re-render on every update
  useEffectA(() => {
    const id = requestAnimationFrame(() => {
      if (window.lucide && window.lucide.createIcons) {
        window.lucide.createIcons();
      }
    });
    return () => cancelAnimationFrame(id);
  });

  const commonProps = { density: tweaks.density };
  const PAGES = {
    monitor: MonitorPage,
    tenants: TenantsPage,
    'tenant-detail': TenantDetailPage,
    'tenant-grab': TenantGrabPage,
    'tenant-resources': TenantResourcesPage,
    'tenant-traffic': TenantTrafficPage,
    'tenant-audit': TenantAuditPage,
    'tenant-cost': TenantCostPage,
    'tenant-quota': TenantQuotaPage,
    'tenant-boot-create': TenantBootCreatePage,
    instances: InstancesPage,
    network: NetworkPage,
    grab: GrabPage,
    regions: RegionsPage,
    logs: LogsPage,
    // 域名与 CDN 3 子菜单 · 密钥配置(域名服务商) / CF / EO
    proxyKeyConfig: ProxyKeyConfigPage,
    cfManage:       CFManagePage,
    eoManage:       EOManagePage,
    // 开发配置 · 对齐原项目 sidebar.dev.config
    keyConfig: KeyConfigPage,
    // 我的工具 4 子菜单 · 对齐原项目 sidebar.my.tools
    notifyMgmt: NotifyMgmtPage,
    memPage:    MemPage,
    migPage:    MigPage,
    mfaBackup:  MfaBackupPage,
    // AI 对话 · 全屏沉浸式工作台（对齐 macOS 客户端 AiChatView）
    aiChat:     AiChatPage,
    mail: MailPage,
    object: ObjectPage,
    blockStorage: BlockStoragePage,
    registry: RegistryPage,
    ai: AIPage,
    link: LinkPage,
    resList: ResListPage,
    resCloudInit: ResCloudInitPage,
    // 系统管理 4 子菜单 · 严格对齐原项目
    sysIpQuality: SysIpQualityPage,
    sysLogs:      SysLogsPage,
    sysSetting:   SysSettingPage,
    sysVpnProxy:  SysVpnProxyPage,
    // 保留旧路由 · 兼容(此前叫 sysNotify)
    sysNotify:    NotifyPage,
  };
  // 子页 → 父级 nav 高亮映射:子页在侧边栏不出现,但要让父项保持 active 态
  const CHILD_PAGES = {
    'tenant-detail': 'tenants',
    'tenant-grab': 'tenants',      // 从租户菜单进的"查看开机"归属"租户管理"
    'tenant-resources': 'tenants', // 资源列表也是租户的下钻
    'tenant-traffic': 'tenants',   // 实例流量监控归属"租户管理"
    'tenant-audit': 'tenants',     // 审计日志归属"租户管理"
    'tenant-cost': 'tenants',      // 费用统计归属"租户管理"
    'tenant-quota': 'tenants',     // 账号配额归属"租户管理"
    'tenant-boot-create': 'tenants', // 创建实例归属"租户管理"
  };
  // 若上次停在依赖 ctx 的子页但 ctx 丢了,回退到 tenants 列表。
  // 租户是否仍存在由详情页对应的后端请求判定，不能依赖本地模拟列表。
  let effectivePage = page;
  const isChildPage = page in CHILD_PAGES;
  if (isChildPage && !detailCtx?.tenantId) effectivePage = 'tenants';
  const PageComp = PAGES[effectivePage] || MonitorPage;
  // 侧边栏高亮:子页归属父项
  const activeNavId = CHILD_PAGES[effectivePage] || effectivePage;
  // 子页需要额外注入 ctx + 导航函数
  const pageProps = (effectivePage in CHILD_PAGES)
    ? { ...commonProps, ctx: detailCtx, navigate, updateDetailCtx }
    : commonProps;
  const sidebarCollapsed = isTabletLayout ? !tabletSidebarOpen : tweaks.sidebarCollapsed;
  const toggleSidebar = () => {
    if (isTabletLayout) {
      setTabletSidebarOpen((open) => !open);
      return;
    }
    setTweak('sidebarCollapsed', !tweaks.sidebarCollapsed);
  };

  // Not signed in → render the auth SPA and skip the whole app shell.
  // The auth page still respects theme/accent/lang because those are set on
  // <html>/CSS variables above and via LangProvider around this component.
  if (authState === 'checking') {
    return (
      <BrandLoading
        rememberMeta={rememberMeta}
        phase={restorePhase}
        latencyMs={restoreLatencyMs}
        appVersion={splashVersion}
        design={currentAppearance.design}
        onEscape={logout}
      />
    );
  }
  if (authState === 'anonymous') {
    return <AuthPage
      onLogin={login}
      theme={tweaks.theme}
      onChangeTheme={(value) => setTweak('theme', value)}
      design={currentAppearance.design}
      onChangeDesign={setDesign}
      authView={route.params.authView || 'login'}
      onAuthViewChange={(v) => window.ociRouter.go('auth', { authView: v })} />;
  }

  return (
    <div style={{ display: 'flex', minHeight: '100vh', background: 'var(--bg-0)' }}>
      {isTabletLayout && tabletSidebarOpen &&
        <button
          type="button"
          className="tablet-sidebar-backdrop"
          aria-label={tr('common.close')}
          onClick={() => setTabletSidebarOpen(false)} />
      }
      {isTabletLayout
        ? <div className="tablet-sidebar-slot">
            <Sidebar
              activePage={activeNavId}
              onNavigate={navigate}
              collapsed={sidebarCollapsed}
              tabletOverlay={tabletSidebarOpen}
              onNavigateComplete={() => setTabletSidebarOpen(false)} />
          </div>
        : <Sidebar
            activePage={activeNavId}
            onNavigate={navigate}
            collapsed={sidebarCollapsed} />
      }
      
      <div style={{ flex: 1, display: 'flex', flexDirection: 'column', minWidth: 0 }}>
        <Topbar
          theme={tweaks.theme}
          onChangeTheme={(v) => setTweak('theme', v)}
          design={currentAppearance.design}
          onChangeDesign={setDesign}
          lang={lang}
          onToggleLang={() => setLang(lang === 'zh' ? 'en' : 'zh')}
          collapsed={sidebarCollapsed}
          onToggleCollapse={toggleSidebar}
          accent={currentAppearance.accent}
          onChangeAccent={setAccent}
          density={tweaks.density}
          onToggleDensity={() => setTweak('density', tweaks.density === 'compact' ? 'comfortable' : 'compact')}
          currentTime={now} />
        
        <main style={{
          flex: 1,
          padding: "16px",
          overflow: 'auto',
          display: 'flex',
          flexDirection: 'column',
          minHeight: 0,
        }}>
          <div key={effectivePage} data-screen-label={labelFor(effectivePage)} className="page-anim" style={{
            display: 'flex',
            flexDirection: 'column',
            flex: 1,
            minHeight: 0,
          }}>
            <PageComp {...pageProps} />
          </div>
        </main>
      </div>

      <TweaksPanel title="Tweaks" defaultOpen={false}>
        <TweakSection title={tr('tw.section.language')}>
          <TweakRadio
            label={tr('tw.lang')}
            value={lang}
            onChange={(v) => setLang(v)}
            options={[
            { value: 'zh', label: tr('tw.lang.zh') },
            { value: 'en', label: tr('tw.lang.en') }]
            } />
          
        </TweakSection>

        <TweakSection title={tr('tw.section.theme')}>
          <TweakRadio
            label={tr('appearance.design')}
            value={currentAppearance.design}
            onChange={setDesign}
            options={[
              { value: 'claude', label: tr('appearance.claude') },
              { value: 'classic', label: tr('appearance.classic') },
            ]} />
          <TweakRadio
            label={tr('tw.mode')}
            value={tweaks.theme}
            onChange={(v) => setTweak('theme', v)}
            options={[
            { value: 'dark', label: tr('tw.mode.dark') },
            { value: 'light', label: tr('tw.mode.light') },
            { value: 'system', label: tr('theme.system') }]
            } />
          
          {(() => {
            // TweakColor 只支持"色值字符串" or "色值字符串数组"两种 option 形态
            // 所以我们:options 传色值字符串;value 用当前 preset 对应的色值字符串;onChange 时反查回 preset key
            const colorOf = (k) => accentColorOf(k);
            const accentOptions = Object.keys(ACCENT_PRESETS).map(colorOf);
            // 归一化:把可能是 string/旧对象 的 tweaks.accent 收敛到 preset key
            const currentKey = currentAppearance.accent;
            const currentColor = colorOf(ACCENT_PRESETS[currentKey] ? currentKey : 'coral');
            const colorToKey = Object.fromEntries(Object.keys(ACCENT_PRESETS).map(k => [colorOf(k), k]));
            return (
              <TweakColor
                label={tr('tw.accent')}
                value={currentColor}
                onChange={(v) => setAccent(colorToKey[v] || 'coral')}
                options={accentOptions}
              />
            );
          })()}
          
        </TweakSection>

        <TweakSection title={tr('tw.section.layout')}>
          <TweakRadio
            label={tr('tw.density')}
            value={tweaks.density}
            onChange={(v) => setTweak('density', v)}
            options={[
            { value: 'compact', label: tr('tw.density.compact') },
            { value: 'comfortable', label: tr('tw.density.comfortable') }]
            } />
          
          <TweakToggle
            label={tr('tw.sidebarCollapsed')}
            value={tweaks.sidebarCollapsed}
            onChange={(v) => setTweak('sidebarCollapsed', v)} />
          
        </TweakSection>

        <TweakSuggestionBar
          suggestions={[
          tr('tw.suggestion.grabRate'),
          tr('tw.suggestion.usdCost'),
          tr('tw.suggestion.ipSearch'),
          tr('tw.suggestion.grabRateGauge'),
          tr('tw.suggestion.tenantDays')]
          } />
        
      </TweaksPanel>
    </div>);

}

function formatTime(d) {
  const pad = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
}

function labelFor(page) {
  const map = {
    monitor: tr('app.ba76c3'), tenants: tr('app.f0f7e8'),
    'tenant-detail': tr('app.6046be'),
    'tenant-grab': tr('app.2f047d'),
    'tenant-resources': tr('app.73d1f1'),
    'tenant-traffic': '实例流量监控',
    'tenant-audit': '审计日志',
    'tenant-cost': '费用统计',
    'tenant-boot-create': '创建开机任务',
    instances: tr('app.cd50e3'),
    network: tr('nav.network'),
    blockStorage: tr('nav.blockStorage'),
    registry: tr('nav.registry'),
    grab: tr('app.8c19ed'), regions: tr('app.d3d0e3'), logs: tr('app.61eb6d'),
    proxyKeyConfig: tr('app.215666'), cfManage: tr('app.ed4f87'), eoManage: tr('app.4c89a3'),
    resList: tr('app.2451f9'),
    sysIpQuality: tr('app.fe8d16'), sysLogs: tr('app.642fc2'),
    sysSetting: tr('app.b6225b'), sysVpnProxy: tr('app.a57f7d'),
    notifyMgmt: tr('app.4dda7a'), memPage: tr('app.84aae6'),
    migPage: tr('app.2a0005'), mfaBackup: tr('app.0c7c83'),
    aiChat: tr('nav.aiChat'),
    keyConfig: tr('app.a10eb8'),
  };
  return map[page] || page;
}

ReactDOM.createRoot(document.getElementById('root')).render(<App />);
