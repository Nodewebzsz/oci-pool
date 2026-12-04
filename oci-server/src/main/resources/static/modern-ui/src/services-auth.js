// Authentication request constructors. No JSX so it runs under the Node test
// runner and in the browser after api.jsx/contracts.js.
(function installOciAuthServices(global) {
  'use strict';
  const api = global.ociApi;
  const contracts = global.ociContracts;
  const S = {};

  function mark(fn, method, path, encoding) { fn.endpoint = { method: method, path: path, encoding: encoding }; return fn; }
  function formBody(params) {
    const usp = new URLSearchParams();
    for (const k in params || {}) {
      const v = params[k];
      if (v !== undefined && v !== null && v !== '') usp.set(k, String(v));
    }
    return usp;
  }

  S.login = mark(function login(input) {
    const o = input || {};
    const body = new URLSearchParams();
    body.set('username', contracts.id(o.username, 'username'));
    body.set('password', o.password != null ? String(o.password) : '');
    if (o.verificationCode != null && o.verificationCode !== '') body.set('verificationCode', String(o.verificationCode));
    if (o.mfaCode != null && o.mfaCode !== '') body.set('mfaCode', String(o.mfaCode));
    if (o.remember || o.rememberMe) body.set('remember-me', 'on');
    return api.request('/perform_login', { method: 'POST', body: body });
  }, 'POST', '/perform_login', 'query-string');

  S.logout = mark(function logout() {
    return api.request('/perform_logout', { method: 'POST', body: formBody({}) });
  }, 'POST', '/perform_logout', 'query-string');

  S.userInfo = mark(function userInfo() {
    return api.request('/api/userInfo');
  }, 'GET', '/api/userInfo', 'query-string');

  S.registerFirstUser = mark(function registerFirstUser(input) {
    const o = input || {};
    return api.request('/api/register-first-user', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: contracts.id(o.username, 'username'), password: o.password }),
    });
  }, 'POST', '/api/register-first-user', 'application/json');

  S.sendVerificationCode = mark(function sendVerificationCode(input) {
    const o = input || {};
    return api.request('/api/send-verification-code', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: contracts.id(o.username, 'username') }),
    });
  }, 'POST', '/api/send-verification-code', 'application/json');

  S.sendResetCode = mark(function sendResetCode(input) {
    const o = input || {};
    return api.request('/api/send-reset-code', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: contracts.id(o.username, 'username') }),
    });
  }, 'POST', '/api/send-reset-code', 'application/json');

  S.verifyResetCode = mark(function verifyResetCode(input) {
    const o = input || {};
    return api.request('/api/verify-reset-code', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: contracts.id(o.username, 'username'), verificationCode: contracts.id(o.verificationCode, 'verificationCode') }),
    });
  }, 'POST', '/api/verify-reset-code', 'application/json');

  S.resetPassword = mark(function resetPassword(input) {
    const o = input || {};
    const resetToken = contracts.id(o.resetToken, 'resetToken');
    return api.request('/api/reset-password', {
      method: 'POST', headers: { 'Content-Type': 'application/json', 'Reset-Token': resetToken },
      body: JSON.stringify({ username: contracts.id(o.username, 'username'), resetToken: resetToken }),
    });
  }, 'POST', '/api/reset-password', 'application/json');

  S.messageEnabled = mark(function messageEnabled() {
    return api.request('/api/config/message-enabled');
  }, 'GET', '/api/config/message-enabled', 'query-string');

  S.mfaEnabled = mark(function mfaEnabled() {
    return api.request('/api/config/mfa-enabled');
  }, 'GET', '/api/config/mfa-enabled', 'query-string');

  global.ociServices = global.ociServices || {};
  global.ociServices.auth = Object.freeze(S);

  // NOTE: 仅持久化非敏感免登展示元数据（用户名与 30 天预期过期时间），
  // 真实登录态仍完全以服务端 HttpOnly Sa-Token Cookie 与 /api/userInfo 校验结果为准。
  const REMEMBER_META_KEY = 'ocip_remember_meta';
  const REMEMBER_PREF_KEY = 'ocip_remember_pref';
  const REMEMBER_TTL_MS = 30 * 24 * 60 * 60 * 1000;

  function resolveStorage(storage) {
    if (storage) return storage;
    try {
      return global.localStorage || null;
    } catch (_) {
      return null;
    }
  }

  /**
   * 脱敏展示用户名，避免在欢迎过渡页暴露完整账号
   * @param {string} raw 原始用户名
   * @returns {string} 脱敏后的用户名
   */
  function maskUsername(raw) {
    const trimmed = String(raw || '').trim();
    if (!trimmed) return 'a***n';
    if (trimmed.length <= 2) return trimmed[0] + '***';
    return trimmed[0] + '***' + trimmed[trimmed.length - 1];
  }

  /**
   * 读取当前有效的 30 天免登展示元数据；过期或损坏时自动清理
   */
  function readRememberMeta(storage, nowMs) {
    const store = resolveStorage(storage);
    if (!store) return null;
    try {
      const raw = store.getItem(REMEMBER_META_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw);
      const now = typeof nowMs === 'number' ? nowMs : Date.now();
      if (!parsed || parsed.enabled !== true || typeof parsed.expiresAt !== 'number' || parsed.expiresAt <= now) {
        store.removeItem(REMEMBER_META_KEY);
        return null;
      }
      return {
        enabled: true,
        username: String(parsed.username || '').trim(),
        savedAt: typeof parsed.savedAt === 'number' ? parsed.savedAt : now,
        expiresAt: parsed.expiresAt,
      };
    } catch (_) {
      try { store.removeItem(REMEMBER_META_KEY); } catch (__) {}
      return null;
    }
  }

  /**
   * 保存或清除 30 天免登展示元数据，并同步记忆复选框偏好
   */
  function saveRememberMeta(username, enabled, storage, nowMs) {
    const store = resolveStorage(storage);
    if (!store) return null;
    const isEnabled = Boolean(enabled);
    try {
      store.setItem(REMEMBER_PREF_KEY, isEnabled ? '1' : '0');
      if (!isEnabled) {
        store.removeItem(REMEMBER_META_KEY);
        return null;
      }
      const now = typeof nowMs === 'number' ? nowMs : Date.now();
      const record = {
        enabled: true,
        username: String(username || '').trim(),
        savedAt: now,
        expiresAt: now + REMEMBER_TTL_MS,
      };
      store.setItem(REMEMBER_META_KEY, JSON.stringify(record));
      return record;
    } catch (_) {
      return null;
    }
  }

  /**
   * 在 /api/userInfo 返回真实用户名后回填已存在的有效免登元数据
   */
  function updateRememberUsername(username, storage, nowMs) {
    const trimmed = String(username || '').trim();
    if (!trimmed) return null;
    const current = readRememberMeta(storage, nowMs);
    if (!current) return null;
    if (current.username === trimmed) return current;
    const store = resolveStorage(storage);
    if (!store) return current;
    const next = { ...current, username: trimmed };
    try {
      store.setItem(REMEMBER_META_KEY, JSON.stringify(next));
    } catch (_) {}
    return next;
  }

  /**
   * 清理当前 30 天免登展示元数据（登出、401 失效或用户主动逃生时调用）
   */
  function clearRememberMeta(storage) {
    const store = resolveStorage(storage);
    if (!store) return;
    try { store.removeItem(REMEMBER_META_KEY); } catch (_) {}
  }

  /**
   * 读取用户上次是否勾选了「记住我 30 天」偏好
   */
  function readRememberPreference(storage) {
    const store = resolveStorage(storage);
    if (!store) return false;
    try { return store.getItem(REMEMBER_PREF_KEY) === '1'; } catch (_) { return false; }
  }

  global.ociRememberMeta = Object.freeze({
    STORAGE_KEY: REMEMBER_META_KEY,
    PREF_KEY: REMEMBER_PREF_KEY,
    TTL_MS: REMEMBER_TTL_MS,
    maskUsername,
    read: readRememberMeta,
    save: saveRememberMeta,
    updateUsername: updateRememberUsername,
    clear: clearRememberMeta,
    readPreference: readRememberPreference,
  });
})(typeof window !== 'undefined' ? window : globalThis);
