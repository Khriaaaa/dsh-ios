#!/usr/bin/env node
// dsh iOS 协议探针：对一个正在运行的 DSH Host 说客户端那套话，把结果打出来。
// 用法：
//   node tools/probe.mjs --host http://127.0.0.1:9923
//   node tools/probe.mjs --host http://127.0.0.1:9923 --token <launch-token>
//   node tools/probe.mjs --host ... --follow <sessionId> --events 20

const args = process.argv.slice(2);
const arg = (name, def = undefined) => {
  const i = args.indexOf('--' + name);
  return i >= 0 ? args[i + 1] : def;
};

const host = arg('host', 'http://127.0.0.1:9923');
const token = arg('token');
const follow = arg('follow');
const maxEvents = Number(arg('events', '20'));
const origin = new URL(host).origin;

let cookie = null;

async function authenticate() {
  if (!token) { console.log('[auth] 没有 --token，直接试匿名调用'); return; }
  const url = new URL(origin);
  url.searchParams.set('token', token);
  const res = await fetch(url, { redirect: 'manual' });
  const setCookie = res.headers.get('set-cookie');
  console.log('[auth] GET /?token=… →', res.status, setCookie ? '(拿到 Set-Cookie)' : '(无 Set-Cookie)');
  if (setCookie) cookie = setCookie.split(';')[0].trim();
}

async function call(method, payload) {
  const body = JSON.stringify({
    type: 'client-request',
    rpcId: crypto.randomUUID(),
    method,
    payload: { args: payload ?? {} },
  });
  const res = await fetch(origin + '/api/' + method, {
    method: 'POST',
    headers: { 'content-type': 'application/json', ...(cookie ? { cookie } : {}) },
    body,
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* 非 JSON */ }
  const result = json?.result;
  if (result?.ok === true) return result.value;
  const error = result?.error ?? json?.error ?? { code: 'HTTP_' + res.status, message: text.slice(0, 200) };
  throw new Error(method + ' → ' + JSON.stringify(error).slice(0, 300));
}

function openStream(endpoint, payload, { onFrame, onEnd, onError }) {
  const wsUrl = origin.replace(/^http/, 'ws') + '/api/remote.mux';
  const ws = new WebSocket(wsUrl, { headers: cookie ? { cookie } : {} });
  const streamId = crypto.randomUUID();
  ws.addEventListener('open', () => {
    ws.send(JSON.stringify({ type: 'open', streamId, endpoint, payload: { args: payload ?? {} } }));
  });
  ws.addEventListener('message', (ev) => {
    const frame = JSON.parse(ev.data);
    if (frame.streamId !== streamId) return;
    if (frame.type === 'item') onFrame(frame.value);
    else if (frame.type === 'end') { onEnd?.(); ws.close(); }
    else if (frame.type === 'error') { onError?.(frame.error); ws.close(); }
  });
  ws.addEventListener('error', (e) => onError?.(e?.message ?? 'ws error'));
  return () => ws.close();
}

(async () => {
  console.log('[host]', origin);
  await authenticate();
  const sessions = await call('session/list', { _request: {} });
  const rows = sessions?.sessions ?? sessions ?? [];
  console.log('[session/list] 顶层键:', Object.keys(sessions ?? {}).join(','));
  console.log('[session/list] 会话数:', Array.isArray(rows) ? rows.length : '(非数组)');
  console.log(JSON.stringify(Array.isArray(rows) ? rows.slice(0, 2) : rows, null, 1).slice(0, 1800));

  const target = follow ?? (Array.isArray(rows) ? (rows[0]?.id ?? rows[0]?.sessionId) : undefined);
  if (target) {
    console.log('\n[session/page]', target, '—— 冷启动读历史');
    const page = await call('session/page', { request: { address: { kind: 'session', sessionId: target }, maxMessages: 3 } });
    const records = page?.records ?? [];
    console.log('[session/page] 记录数:', records.length, 'hasMore:', page?.hasMore);
    for (const r of records.slice(0, 3)) console.log('  ', JSON.stringify(r).slice(0, 220));
  }
  if (follow) {
    console.log('\n[session/follow] 订阅直播，最多', maxEvents, '帧');
    let n = 0;
    openStream('session/follow', { request: { address: { kind: 'session', sessionId: follow }, activate: false, assistantStream: true } }, {
      onFrame: (v) => { console.log('  item', JSON.stringify(v).slice(0, 200)); if (++n >= maxEvents) process.exit(0); },
      onEnd: () => console.log('  end'),
      onError: (e) => console.log('  error', JSON.stringify(e)),
    });
    setTimeout(() => process.exit(0), 8000);
  }
})().catch((e) => { console.error('[失败]', e.message); process.exit(1); });
