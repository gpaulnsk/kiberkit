#!/usr/bin/env node
// Weekly refresh of https://kiberkit.duckdns.org/1c/ from https://rebel666.fun/82_b.
// Fetches the live page through an SSH SOCKS tunnel to the Kiberkit VPS:
//  - solves the Cloudflare Turnstile challenge in headless Chrome (clicks checkbox),
//  - downloads the page in parallel HTTP Range chunks (a single response is cut at ~41s),
//  - rewrites relative URLs to https://rebel666.fun/... and favicon to /logo-64.png,
//  - deploys to /var/www/kit/1c/index.html only when the transformed hash changed.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import net from 'node:net';
import crypto from 'node:crypto';
import { spawn, execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const LOG_FILE = path.join(ROOT, 'logs', 'update-1c.log');
const VPS = 'root@46.226.165.226';
const SSH_KEY = 'C:\\Users\\Paul\\.ssh\\id_ed25519';
const SSH_EXE = 'C:\\Windows\\System32\\OpenSSH\\ssh.exe';
const SCP_EXE = 'C:\\Windows\\System32\\OpenSSH\\scp.exe';
const CURL_EXE = 'C:\\Windows\\System32\\curl.exe';
const CHROME_EXE = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const TARGET_URL = 'https://rebel666.fun/82_b';
const SITE_URL = 'https://kiberkit.duckdns.org/1c/';
const REMOTE_PAGE = '/var/www/kit/1c/index.html';
const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0.0.0 Safari/537.36';
const CHUNK = 4000;
const WORKERS = 6;
const execFileP = promisify(execFile);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function log(msg) {
  const line = `[${new Date().toISOString()}] ${msg}`;
  console.log(line);
  try {
    fs.mkdirSync(path.dirname(LOG_FILE), { recursive: true });
    fs.appendFileSync(LOG_FILE, line + '\n', 'utf8');
  } catch {}
}

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

function transform(rawText) {
  let changed = 0;
  const out = rawText.replace(/\b(href|src|action)\s*=\s*(["'])(.*?)\2/gi, (m, attr, q, val) => {
    const v = val.trim();
    if (!v || /^(?:#|https?:\/\/|\/\/|data:|mailto:|javascript:|tel:)/i.test(v)) return m;
    let nv;
    if (attr.toLowerCase() === 'href' && v.toLowerCase().endsWith('favicon.ico')) {
      nv = '/logo-64.png';
    } else {
      try {
        nv = new URL(v, TARGET_URL).href;
      } catch {
        return m;
      }
    }
    if (nv !== val) changed++;
    return `${attr}=${q}${nv}${q}`;
  });
  return { out, changed };
}

function freePort() {
  return new Promise((resolve, reject) => {
    const s = net.createServer();
    s.unref();
    s.once('error', reject);
    s.listen(0, '127.0.0.1', () => {
      const p = s.address().port;
      s.close(() => resolve(p));
    });
  });
}

function killTree(pid) {
  if (!pid) return;
  try {
    execFile('C:\\Windows\\System32\\taskkill.exe', ['/PID', String(pid), '/T', '/F'], { windowsHide: true }, () => {});
  } catch {}
}

async function runCurl(args, timeoutMs = 90000) {
  try {
    const { stdout, stderr } = await execFileP(CURL_EXE, args, { timeout: timeoutMs, maxBuffer: 1024 * 1024, windowsHide: true });
    return { ok: true, code: 0, stdout: String(stdout), stderr: String(stderr) };
  } catch (e) {
    return { ok: false, code: e.code ?? -1, stdout: String(e.stdout || ''), stderr: String(e.stderr || e.message || ''), killed: !!e.killed };
  }
}

async function startTunnel() {
  const port = await freePort();
  const proc = spawn(SSH_EXE, [
    '-N', '-D', `127.0.0.1:${port}`,
    '-o', 'BatchMode=yes', '-o', 'ExitOnForwardFailure=yes', '-o', 'ConnectTimeout=15',
    '-o', 'ServerAliveInterval=20', '-o', 'ServerAliveCountMax=3',
    '-o', 'StrictHostKeyChecking=accept-new',
    '-i', SSH_KEY, '-o', 'IdentitiesOnly=yes', VPS,
  ], { stdio: ['ignore', 'ignore', 'pipe'], windowsHide: true });
  let err = '';
  proc.stderr.on('data', (d) => { err += d.toString(); });
  for (let i = 0; i < 80; i++) {
    if (proc.exitCode !== null) throw new Error(`SSH tunnel exited (${proc.exitCode}): ${err.slice(-300)}`);
    const ok = await new Promise((resolve) => {
      const s = net.connect({ host: '127.0.0.1', port });
      const done = (v) => { try { s.destroy(); } catch {} resolve(v); };
      s.setTimeout(400);
      s.once('connect', () => done(true));
      s.once('error', () => done(false));
      s.once('timeout', () => done(false));
    });
    if (ok) return { proc, port };
    await sleep(250);
  }
  killTree(proc.pid);
  throw new Error(`SSH tunnel did not start: ${err.slice(-300)}`);
}

async function sshRun(cmd, timeoutMs = 60000) {
  const { stdout, stderr } = await execFileP(SSH_EXE, [
    '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15', '-o', 'StrictHostKeyChecking=accept-new',
    '-i', SSH_KEY, '-o', 'IdentitiesOnly=yes', VPS, cmd,
  ], { timeout: timeoutMs, maxBuffer: 2 * 1024 * 1024, windowsHide: true });
  return { stdout: String(stdout).trim(), stderr: String(stderr).trim() };
}

async function scpFile(localPath, remotePath) {
  await execFileP(SCP_EXE, [
    '-q', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15', '-o', 'StrictHostKeyChecking=accept-new',
    '-i', SSH_KEY, '-o', 'IdentitiesOnly=yes', localPath, `${VPS}:${remotePath}`,
  ], { timeout: 90000, windowsHide: true });
}

async function resolveTargetIp(socksPort) {
  try {
    const r = await runCurl([
      '-sS', '-m', '15', '--socks5-hostname', `127.0.0.1:${socksPort}`,
      'https://dns.google/resolve?name=rebel666.fun&type=A',
    ], 20000);
    if (r.ok) {
      const j = JSON.parse(r.stdout);
      const a = (j.Answer || []).find((x) => x.type === 1);
      if (a && /^\d+\.\d+\.\d+\.\d+$/.test(a.data)) return a.data;
    }
  } catch {}
  return '188.114.96.1';
}

async function solveChallenge(socksPort) {
  const cdpPort = await freePort();
  const prof = path.join(os.tmpdir(), `kk-1c-chrome-${Date.now()}-${Math.random().toString(16).slice(2)}`);
  fs.mkdirSync(prof, { recursive: true });
  const ip = await resolveTargetIp(socksPort);
  const child = spawn(CHROME_EXE, [
    '--headless=new', '--disable-gpu', '--disable-dev-shm-usage',
    `--user-data-dir=${prof}`, `--remote-debugging-port=${cdpPort}`, '--remote-allow-origins=*',
    '--no-first-run', '--no-default-browser-check', '--disable-blink-features=AutomationControlled',
    '--lang=ru-RU,ru', '--window-size=1366,900',
    `--user-agent=${UA}`,
    `--proxy-server=socks5://127.0.0.1:${socksPort}`,
    `--host-resolver-rules=MAP rebel666.fun ${ip}, MAP *.rebel666.fun ${ip}`,
    'about:blank',
  ], { stdio: 'ignore', windowsHide: true });
  let ws = null;
  try {
    let ver = null;
    for (let i = 0; i < 80; i++) {
      if (child.exitCode !== null) throw new Error(`Chrome exited early (${child.exitCode})`);
      try {
        const r = await fetch(`http://127.0.0.1:${cdpPort}/json/version`);
        ver = await r.json(); break;
      } catch { await sleep(250); }
    }
    if (!ver) throw new Error('Chrome CDP not reachable');
    const target = await (await fetch(`http://127.0.0.1:${cdpPort}/json/new?about:blank`, { method: 'PUT' })).json();
    ws = new WebSocket(target.webSocketDebuggerUrl);
    let id = 0;
    const pending = new Map();
    ws.onmessage = (ev) => {
      let m; try { m = JSON.parse(ev.data); } catch { return; }
      if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
    };
    await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
    const send = (method, params = {}) => new Promise((res) => { const i = ++id; pending.set(i, res); ws.send(JSON.stringify({ id: i, method, params })); });
    await send('Page.enable');
    await send('Runtime.enable');
    await send('Network.enable');
    await send('Page.navigate', { url: TARGET_URL });
    let passed = false;
    let lastTitle = '';
    for (let i = 0; i < 50; i++) {
      await sleep(1000);
      const r = await send('Runtime.evaluate', {
        expression: `JSON.stringify({t:document.title||'',u:location.href,len:document.documentElement?document.documentElement.outerHTML.length:0})`,
        returnByValue: true,
      });
      let v = {}; try { v = JSON.parse(r.result?.result?.value || '{}'); } catch {}
      lastTitle = String(v.t || '');
      const tl = lastTitle.toLowerCase();
      const ch = !tl || tl.includes('момент') || tl.includes('moment');
      if (ch) {
        if ([2, 6, 10, 16, 24, 34].includes(i)) {
          await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: 247, y: 337 });
          await send('Input.dispatchMouseEvent', { type: 'mousePressed', x: 247, y: 337, button: 'left', clickCount: 1 });
          await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: 247, y: 337, button: 'left', clickCount: 1 });
        }
      } else if (v.len > 1000 && String(v.u || '').startsWith('https://rebel666.fun/')) {
        passed = true;
        break;
      }
    }
    if (!passed) throw new Error(`Cloudflare challenge not passed (title=${lastTitle})`);
    let cookie = null;
    for (let tries = 0; tries < 10 && !cookie; tries++) {
      const c = await send('Network.getAllCookies');
      const list = c.result?.cookies || [];
      const cf = list.find((x) => x.name === 'cf_clearance' && String(x.domain).includes('rebel666.fun'));
      if (cf) cookie = cf.value;
      else await sleep(300);
    }
    if (!cookie) throw new Error('cf_clearance cookie not found');
    try { await send('Browser.close'); } catch {}
    return cookie;
  } finally {
    try { if (ws) ws.close(); } catch {}
    killTree(child.pid);
    await sleep(600);
    try { fs.rmSync(prof, { recursive: true, force: true, maxRetries: 5, retryDelay: 300 }); } catch {}
  }
}

function chunkRanges(total) {
  const ranges = [];
  for (let p = 0; p < total; p += CHUNK) ranges.push([p, Math.min(p + CHUNK - 1, total - 1)]);
  return ranges;
}

async function fetchChunk(socksPort, cookie, tmpDir, start, end) {
  const want = end - start + 1;
  const file = path.join(tmpDir, `${String(start).padStart(6, '0')}.bin`);
  if (fs.existsSync(file) && fs.statSync(file).size === want) return { ok: true, cached: true };
  let last = '';
  for (let attempt = 1; attempt <= 3; attempt++) {
    try { fs.rmSync(file, { force: true }); } catch {}
    const r = await runCurl([
      '-sS', '-m', '75', '--http1.1', '--socks5-hostname', `127.0.0.1:${socksPort}`,
      '-A', UA, '-H', `Cookie: cf_clearance=${cookie}`,
      '-H', 'Accept-Encoding: identity', '-H', `Range: bytes=${start}-${end}`,
      '-o', file, '-w', '%{http_code} %{size_download}', TARGET_URL,
    ], 85000);
    const out = r.stdout.trim();
    const size = fs.existsSync(file) ? fs.statSync(file).size : 0;
    if (r.ok && out.startsWith('206 ') && size === want) return { ok: true, size };
    last = `attempt=${attempt} code=${r.code} out=${out} size=${size} err=${r.stderr.slice(-80)}`;
    if (out.startsWith('403')) return { ok: false, auth: true, err: last };
    await sleep(1200);
  }
  return { ok: false, err: `range ${start}-${end}: ${last}` };
}

async function fetchFullPage(socksPort, tmpDir) {
  let lastErr = null;
  for (let round = 1; round <= 2; round++) {
    try {
      const cookie = await solveChallenge(socksPort);
      log(`challenge passed (round ${round}), cookie_len=${cookie.length}`);
      const hdr = path.join(tmpDir, 'head.hdr');
      const dump = path.join(tmpDir, 'head.bin');
      const first = await runCurl([
        '-sS', '-m', '40', '--http1.1', '--socks5-hostname', `127.0.0.1:${socksPort}`,
        '-A', UA, '-H', `Cookie: cf_clearance=${cookie}`,
        '-H', 'Accept-Encoding: identity', '-H', 'Range: bytes=0-0',
        '-D', hdr, '-o', dump, '-w', '%{http_code} %{size_download}', TARGET_URL,
      ], 50000);
      const h = fs.existsSync(hdr) ? fs.readFileSync(hdr, 'utf8') : '';
      const m = /content-range:\s*bytes\s+0-0\/(\d+)/i.exec(h);
      if (!first.ok || !first.stdout.trim().startsWith('206') || !m) {
        throw new Error(`range probe failed: code=${first.code} out=${first.stdout.trim()} err=${first.stderr.slice(-120)}`);
      }
      const total = Number(m[1]);
      if (!Number.isFinite(total) || total < 50000 || total > 20 * 1024 * 1024) throw new Error(`unexpected total ${total}`);
      log(`page total=${total} bytes, chunks=${Math.ceil(total / CHUNK)}`);
      const chunksDir = path.join(tmpDir, 'chunks');
      fs.mkdirSync(chunksDir, { recursive: true });
      const items = chunkRanges(total);
      let idx = 0;
      let failure = null;
      const workers = Array.from({ length: WORKERS }, async () => {
        while (idx < items.length && !failure) {
          const cur = items[idx++];
          const res = await fetchChunk(socksPort, cookie, chunksDir, cur[0], cur[1]);
          if (!res.ok) { failure = res; return; }
        }
      });
      await Promise.all(workers);
      if (failure) {
        const e = new Error(failure.err || 'chunk failed');
        e.auth = !!failure.auth;
        throw e;
      }
      const bufs = [];
      for (const [s] of items) {
        const f = path.join(chunksDir, `${String(s).padStart(6, '0')}.bin`);
        bufs.push(fs.readFileSync(f));
      }
      const raw = Buffer.concat(bufs);
      if (raw.length !== total) throw new Error(`assembled ${raw.length} != ${total}`);
      const text = raw.toString('utf8');
      if (!/<title>[^<]*Предприятие/i.test(text.slice(0, 30000)) || !text.includes('buh30') || text.lastIndexOf('</html>') < text.length - 200) {
        throw new Error('assembled page failed validation (not complete page)');
      }
      return raw;
    } catch (e) {
      lastErr = e;
      log(`fetch round ${round} failed: ${e.message}`);
      await sleep(2000);
    }
  }
  throw lastErr || new Error('fetch failed');
}

async function verifySite(expectedHash, tmpDir) {
  const out = path.join(tmpDir, 'site-check.html');
  const r = await runCurl(['-sS', '-m', '25', '--noproxy', '*', '-o', out, '-w', '%{http_code}', SITE_URL], 35000);
  if (!r.ok || r.stdout.trim() !== '200' || !fs.existsSync(out)) return false;
  const h = sha256(fs.readFileSync(out));
  return h === expectedHash;
}

async function main() {
  if (process.argv[2] === '--transform-only') {
    const raw = fs.readFileSync(process.argv[3], 'utf8');
    const { out, changed } = transform(raw);
    fs.writeFileSync(process.argv[4], out, 'utf8');
    console.log(`transform-only changed=${changed} sha256=${sha256(Buffer.from(out, 'utf8'))} bytes=${Buffer.byteLength(out, 'utf8')}`);
    return;
  }
  const stamp = new Date().toISOString().replace(/[-:T]/g, '').slice(0, 14);
  const tmpDir = path.join(os.tmpdir(), `kk-1c-update-${stamp}-${process.pid}`);
  fs.mkdirSync(tmpDir, { recursive: true });
  let tunnel = null;
  try {
    const remote = await sshRun(`sha256sum ${REMOTE_PAGE}`);
    const remoteHash = String(remote.stdout).split(/\s+/)[0];
    if (!/^[0-9a-f]{64}$/.test(remoteHash)) throw new Error(`cannot read remote hash: ${remote.stdout} ${remote.stderr}`);
    log(`start: remote_hash=${remoteHash} remote_page=${REMOTE_PAGE}`);

    tunnel = await startTunnel();
    log(`ssh socks tunnel ready on 127.0.0.1:${tunnel.port}`);

    const raw = await fetchFullPage(tunnel.port, tmpDir);
    const rawHash = sha256(raw);
    const text = raw.toString('utf8');
    const { out: transformed, changed } = transform(text);
    const outHash = sha256(Buffer.from(transformed, 'utf8'));
    log(`fetched raw_bytes=${raw.length} raw_sha=${rawHash} rewritten_links=${changed} page_sha=${outHash}`);

    if (outHash === remoteHash && !process.argv.includes('--force')) {
      log('unchanged: remote page hash matches fetched transformed page; no upload');
      const ok = await verifySite(outHash, tmpDir);
      log(`site check: ${ok ? 'OK (hash matches)' : 'WARN (site hash differs/cache)'}`);
      process.exitCode = ok ? 0 : 2;
      return;
    }

    const localPage = path.join(tmpDir, 'index.html');
    const localRaw = path.join(tmpDir, 'source-raw.html');
    fs.writeFileSync(localPage, transformed, 'utf8');
    fs.writeFileSync(localRaw, raw);
    const remoteTmpPage = `/tmp/kk-1c-index-${stamp}.html`;
    const remoteTmpRaw = `/tmp/kk-1c-raw-${stamp}.html`;
    await scpFile(localPage, remoteTmpPage);
    await scpFile(localRaw, remoteTmpRaw);
    const script = [
      'set -e',
      `b=/root/kk-backups-1c/${stamp}`,
      'mkdir -p "$b"',
      `if [ -f ${REMOTE_PAGE} ]; then cp -a ${REMOTE_PAGE} "$b/index.prev.html"; fi`,
      `mv ${remoteTmpRaw} "$b/source-raw.html"`,
      `install -m 644 -o caddy -g caddy ${remoteTmpPage} ${REMOTE_PAGE}`,
      `rm -f ${remoteTmpPage}`,
      `sha256sum ${REMOTE_PAGE}`,
      'ls -1dt /root/kk-backups-1c/*/ 2>/dev/null | tail -n +21 | xargs -r rm -rf',
    ].join('\n');
    const b64 = Buffer.from(script, 'utf8').toString('base64');
    const dep = await sshRun(`echo ${b64} | base64 -d | sh`);
    const newRemoteHash = String(dep.stdout).split(/\s+/)[0];
    if (newRemoteHash !== outHash) throw new Error(`deployed hash mismatch: remote=${newRemoteHash} local=${outHash}`);
    log(`UPDATED site page: old=${remoteHash} new=${newRemoteHash} backup=/root/kk-backups-1c/${stamp}/`);
    const ok = await verifySite(outHash, tmpDir);
    log(`site check: ${ok ? 'OK (hash matches)' : 'WARN (site hash differs)'}`);
    process.exitCode = ok ? 0 : 2;
  } catch (e) {
    log(`ERROR: ${e.stack || e.message || e}`);
    process.exitCode = 1;
  } finally {
    if (tunnel && tunnel.proc) { killTree(tunnel.proc.pid); await sleep(300); }
    try { fs.rmSync(tmpDir, { recursive: true, force: true, maxRetries: 5, retryDelay: 300 }); } catch {}
  }
}

main().catch((e) => {
  log(`FATAL: ${e.stack || e.message || e}`);
  process.exitCode = 1;
});
