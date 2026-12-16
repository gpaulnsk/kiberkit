#!/usr/bin/env node
// route_compare.mjs - WARP vs VPS on the same domains, using the running Kiberkit core.
//
// Temporarily adds two local listeners (127.0.0.1:7901 -> WARP, 7902 -> ChatGPT-Швеция)
// to the live runtime config, reloads the core through its external controller,
// probes a deterministic sample from the audit CSV, then restores the config.
//
// CAVEAT: a config reload recreates the WireGuard proxy. Right after reload the
// local WG session may be degraded (5 s dial timeouts, empty exit IP), which
// biases VPS numbers. Warm up both routes and check the exit IPs; discard a run
// when the VPS IP is empty. For clean VPS numbers prefer the normal 7890 path.
//
// Usage: node tools/audit/route_compare.mjs [--per-group 12]

import fs from 'node:fs';
import path from 'node:path';
import net from 'node:net';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(here, '..', '..');
const DATA = path.join(process.env.APPDATA ?? '', 'Kiberkit', 'Client', 'data');
const RUNTIME = path.join(DATA, 'runtime.yaml');
const AUDIT_CSV = path.join(ROOT, 'artifacts', 'route_audit.csv');
const OUT_CSV = path.join(ROOT, 'artifacts', 'route_compare.csv');
const OUT_MD = path.join(ROOT, 'artifacts', 'route_compare.md');
const TEST_CONFIG = path.join(DATA, 'audit-runtime.yaml');
const GROUPS = ['set:youtube', 'set:telegram', 'set:ai', 'set:HODCA', 'set:discord',
  'set:meta', 'set:tiktok', 'set:netflix', 'set:torrent',
  'list:whitelist', 'list:category-geoblock-ru'];
const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0 Safari/537.36';

const arg = (name, fallback) => {
  const index = process.argv.indexOf(name);
  return index >= 0 ? Number(process.argv[index + 1]) : fallback;
};

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function readRuntime() {
  const text = fs.readFileSync(RUNTIME, 'utf8');
  const secret = (text.match(/^secret:\s*(\S+)/m) ?? [])[1];
  const controller = (text.match(/^external-controller:\s*(\S+)/m) ?? [])[1];
  if (!secret || !controller) throw new Error('runtime.yaml: no secret/external-controller');
  const base = 'http://' + controller;
  return { text, secret, base };
}

async function reloadConfig(base, secret, configPath) {
  const response = await fetch(base + '/configs?force=true', {
    method: 'PUT',
    headers: { Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json' },
    body: JSON.stringify({ path: configPath }),
  });
  const body = await response.text();
  return { status: response.status, body };
}

function waitPort(port, timeoutMs) {
  return new Promise((resolve) => {
    const deadline = Date.now() + timeoutMs;
    const attempt = () => {
      const socket = net.connect(port, '127.0.0.1');
      socket.once('connect', () => { socket.destroy(); resolve(true); });
      socket.once('error', () => {
        socket.destroy();
        if (Date.now() > deadline) resolve(false);
        else setTimeout(attempt, 300);
      });
    };
    attempt();
  });
}

function curlOnce(url, proxy, timeout) {
  const args = ['-s', '-o', 'NUL', '--max-time', String(timeout), '--connect-timeout', '8',
    '-w', '%{http_code}', '-A', UA];
  if (proxy) args.push('-x', proxy);
  else args.push('--noproxy', '*');
  args.push(url);
  const result = spawnSync('curl.exe', args, { encoding: 'utf8' });
  return (result.stdout ?? '').trim() || '000';
}

function curlBody(url, proxy, timeout) {
  const args = ['-s', '--max-time', String(timeout), '--connect-timeout', '8', '-A', UA];
  if (proxy) args.push('-x', proxy);
  args.push(url);
  const result = spawnSync('curl.exe', args, { encoding: 'utf8' });
  return (result.stdout ?? '').trim();
}

function probeBatch(domains, port, threads, timeout) {
  const results = new Map();
  const proxy = 'http://127.0.0.1:' + port;
  for (let start = 0; start < domains.length; start += 200) {
    const chunk = domains.slice(start, start + 200);
    const args = ['--parallel', '--parallel-max', String(threads),
      '--connect-timeout', String(timeout), '--max-time', String(timeout),
      '-s', '-w', '%{url_effective}\t%{http_code}\t%{time_total}\n', '-A', UA, '-x', proxy];
    for (const domain of chunk) args.push('-o', 'NUL', 'https://' + domain + '/');
    const proc = spawnSync('curl.exe', args, { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
    for (const line of (proc.stdout ?? '').split(/\r?\n/)) {
      const match = line.match(/^https:\/\/([^\s/]+)/);
      if (!match) continue;
      const parts = line.split('\t');
      if (parts.length >= 3) results.set(match[1], [parts[1], parts[2]]);
    }
  }
  return results;
}

function readAudit() {
  const rows = [];
  for (const line of fs.readFileSync(AUDIT_CSV, 'utf8').split(/\r?\n/).slice(1)) {
    if (!line.trim()) continue;
    const parts = line.match(/^([^,]+),(".*?"|[^,]*),([^,]+),([^,]+),([^,]+),([^,]*),([^,]+),([^,]*)$/);
    if (!parts) continue;
    rows.push({
      domain: parts[1],
      sources: parts[2].replace(/^"|"$/g, '').split(';'),
      verdict: parts[4],
      direct: parts[7] === '000' ? null : [parts[7], parts[8]],
    });
  }
  return rows;
}

function sample(rows, perGroup) {
  const picked = new Map();
  for (const group of GROUPS) {
    const candidates = rows.filter((row) => row.sources.includes(group) && row.verdict !== 'fail');
    if (!candidates.length) continue;
    const step = Math.max(1, Math.floor(candidates.length / perGroup));
    const chosen = [];
    for (let index = 0; index < candidates.length && chosen.length < perGroup; index += step) {
      chosen.push(candidates[index].domain);
    }
    picked.set(group, chosen);
  }
  return picked;
}

function median(entries) {
  const values = entries.filter(Boolean).map((entry) => Number(entry[1]))
    .filter((value) => Number.isFinite(value)).sort((a, b) => a - b);
  return values.length ? values[Math.floor(values.length / 2)].toFixed(3) : '—';
}

async function main() {
  const perGroup = arg('--per-group', 12);
  const par = arg('--threads', 8);
  for (const file of [RUNTIME, AUDIT_CSV]) {
    if (!fs.existsSync(file)) throw new Error('missing: ' + file);
  }
  const { text, secret, base } = readRuntime();
  const version = await (await fetch(base + '/version', { headers: { Authorization: 'Bearer ' + secret } })).json();
  console.log('core version: ' + version.version);

  const listeners = [
    'listeners:',
    '  - name: audit-warp',
    '    type: mixed',
    '    port: 7901',
    '    listen: 127.0.0.1',
    '    proxy: WARP',
    '  - name: audit-vps',
    '    type: mixed',
    '    port: 7902',
    '    listen: 127.0.0.1',
    '    proxy: ChatGPT-Швеция',
    '',
  ].join('\n');
  const testConfig = text.replace(/^rules:/m, listeners + 'rules:');
  fs.writeFileSync(TEST_CONFIG, testConfig, 'utf8');

  let restored = false;
  try {
    console.log('reloading core with audit listeners...');
    let result = await reloadConfig(base, secret, TEST_CONFIG);
    console.log(`reload status=${result.status} body=${result.body.slice(0, 120)}`);
    if (result.status >= 400) throw new Error('reload rejected');

    const warpUp = await waitPort(7901, 15000);
    const vpsUp = await waitPort(7902, 15000);
    console.log(`listeners: warp=${warpUp} vps=${vpsUp}`);
    if (!warpUp || !vpsUp) throw new Error('audit listeners did not start');

    const warpProxy = 'http://127.0.0.1:7901';
    const vpsProxy = 'http://127.0.0.1:7902';
    const warpIp = curlBody('https://api.ipify.org', warpProxy, 25);
    const vpsIp = curlBody('https://api.ipify.org', vpsProxy, 25);
    console.log(`exit ip: warp=${warpIp} vps=${vpsIp}`);
    console.log('warming up both routes...');
    for (const proxy of [warpProxy, vpsProxy]) {
      for (let i = 0; i < 3; i++) {
        curlOnce('https://api.ipify.org', proxy, 25);
        await sleep(700);
      }
    }
    await sleep(5000);

    const rows = readAudit();
    const picked = sample(rows, perGroup);
    const domains = [...new Set([...picked.values()].flat())];
    console.log(`sampled ${domains.length} domains across ${picked.size} groups`);

    console.log('probing WARP...');
    const warp = probeBatch(domains, 7901, par, 10);
    console.log('probing VPS...');
    const vps = probeBatch(domains, 7902, par, 10);

    const csv = ['domain,group,warp_code,warp_sec,vps_code,vps_sec,direct_code,direct_sec'];
    for (const [group, list] of picked) {
      for (const domain of list) {
        const w = warp.get(domain) ?? null;
        const v = vps.get(domain) ?? null;
        const d = rows.find((row) => row.domain === domain)?.direct ?? null;
        csv.push([domain, group, w?.[0] ?? '000', w?.[1] ?? '', v?.[0] ?? '000', v?.[1] ?? '',
          d?.[0] ?? '000', d?.[1] ?? ''].join(','));
      }
    }
    fs.mkdirSync(path.dirname(OUT_CSV), { recursive: true });
    fs.writeFileSync(OUT_CSV, csv.join('\r\n') + '\r\n', 'utf8');

    const md = ['# WARP vs VPS (Киберкит, тот же профиль)', '',
      `Выборка: до ${perGroup} доменов на группу; WARP — listener 7901, VPS — 7902; таймаут 10 с.`,
      `Exit IP: WARP=${warpIp || '?'}, VPS=${vpsIp || '?'}.`, '',
      '| группа | доменов | WARP жив | VPS жив | оба | только WARP | только VPS | ни одного | мед. WARP | мед. VPS |',
      '|---|---|---|---|---|---|---|---|---|---|'];
    for (const [group, list] of picked) {
      const live = (entry) => entry && entry[0] !== '000';
      const w = list.map((domain) => warp.get(domain)).filter(live);
      const v = list.map((domain) => vps.get(domain)).filter(live);
      const both = list.filter((domain) => live(warp.get(domain)) && live(vps.get(domain))).length;
      const warpOnly = list.filter((domain) => live(warp.get(domain)) && !live(vps.get(domain))).length;
      const vpsOnly = list.filter((domain) => live(vps.get(domain)) && !live(warp.get(domain))).length;
      const neither = list.length - w.length - vpsOnly;
      md.push(`| ${group} | ${list.length} | ${w.length} | ${v.length} | ${both} | ${warpOnly} | ${vpsOnly} | ${neither} | ${median(w)} | ${median(v)} |`);
    }
    fs.writeFileSync(OUT_MD, md.join('\n') + '\n', 'utf8');
    console.log('report: ' + OUT_MD);
    for (const line of md.slice(4)) console.log(line);
  } finally {
    try {
      console.log('restoring original runtime config...');
      const result = await reloadConfig(base, secret, RUNTIME);
      console.log(`restore status=${result.status}`);
      restored = result.status < 400;
      const code = curlOnce('https://api.ipify.org', 'http://127.0.0.1:7890', 20);
      console.log('proxy 7890 check: ' + code);
      if (code === '000') console.warn('WARNING: proxy 7890 did not answer after restore');
    } catch (error) {
      console.error('RESTORE FAILED: ' + error.message);
    } finally {
      try { fs.unlinkSync(TEST_CONFIG); } catch (error) { /* ignore */ }
    }
  }
  if (!restored) process.exitCode = 3;
}

main().catch((error) => {
  console.error(error.stack || error.message);
  process.exitCode = 1;
});
