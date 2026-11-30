import RFB from './vendor/novnc/core/rfb.js';

const screen = document.getElementById('screen');
const status = document.getElementById('status');
let socket;
let display;
let timer;

function post(state) {
  window.webkit?.messageHandlers?.vnc?.postMessage(state);
}

window.disconnectVnc = () => {
  clearTimeout(timer);
  const current = display;
  display = null;
  current?.disconnect();
  socket?.close();
  socket = null;
};

window.connectVnc = (path, labels) => {
  if (!/^\/ws\/vnc\?ticket=[A-Za-z0-9_-]{43}$/.test(path)) {
    post('loadFailed');
    return;
  }
  window.disconnectVnc();
  status.textContent = labels.connecting;
  post('connecting');
  const scheme = location.protocol === 'https:' ? 'wss:' : 'ws:';
  try {
    socket = new WebSocket(`${scheme}//${location.host}${path}`, ['binary']);
    const rfb = new RFB(screen, socket, { shared: true });
    display = rfb;
    rfb.scaleViewport = true;
    rfb.resizeSession = false;
    rfb.qualityLevel = 9;
    rfb.compressionLevel = 0;
    timer = setTimeout(() => {
      window.disconnectVnc();
      post('disconnected');
    }, 20000);
    rfb.addEventListener('connect', () => {
      if (display !== rfb) return;
      clearTimeout(timer);
      status.textContent = '';
      post('connected');
    });
    rfb.addEventListener('disconnect', () => {
      if (display !== rfb) return;
      window.disconnectVnc();
      post('disconnected');
    });
    rfb.addEventListener('credentialsrequired', () => {
      const password = window.prompt(labels.password);
      if (password != null) rfb.sendCredentials({ password });
    });
  } catch {
    window.disconnectVnc();
    post('loadFailed');
  }
};
