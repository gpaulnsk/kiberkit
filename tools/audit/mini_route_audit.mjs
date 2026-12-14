#!/usr/bin/env node
// mini_route_audit.mjs - full route sweep over the Mini profile rules and lists.
//
// Sources:
//   %APPDATA%/Kiberkit/Mini/data/runtime.yaml    explicit rules + RULE-SET targets
//   %APPDATA%/Kiberkit/Mini/data/ruleset/*.yaml  rule-provider payloads
//   tools/lists/{whitelist,category-ru,category-geoblock-ru}.txt
//
// For every unique domain: direct (no proxy) and proxy (127.0.0.1:7890) probes
// with curl --parallel. Writes artifacts/mini_route_audit.{csv,md}.
//
// Usage: node tools/audit/mini_route_audit.mjs [--catalog-only] [--threads 32] [--timeout 6]

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(here, '..', '..');
const DATA = path.join(process.env.APPDATA ?? '', 'Kiberkit', 'Mini', 'data');
const RUNTIME = path.join(DATA, 'runtime.yaml');
const LISTS = path.join(ROOT, 'tools', 'lists');
const OUT_CSV = path.join(ROOT, 'artifacts', 'mini_route_audit.csv');
const OUT_MD = path.join(ROOT, 'artifacts', 'mini_route_audit.md');
const PROXY = 'http://127.0.0.1:7890';
const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0 Safari/537.36';

const LIST_FILES = {
  whitelist: path.join(LISTS, 'whitelist.txt'),
  'category-ru': path.join(LISTS, 'category-ru.txt'),
  'category-geoblock-ru': path.join(LISTS, 'category-geoblock-ru.txt'),
};
const DOMAIN_RE = /^[a-z0-9][a-z0-9.-]*\.[a-z][a-z0-9-]{0,30}$/;
const SKIP = /^(PROCESS-NAME|PROCESS-PATH|GEOIP|IP-CIDR|RULE-SET|AND|OR|NOT|MATCH)/;

function arg(name, fallback) {
  const index = process.argv.indexOf(name);
  return index >= 0 ? process.argv[index + 1] : fallback;
}

function flag(name) {
  return process.argv.includes(name);
}

function normalize(token) {
  if (!token) return null;
  let value = token.trim().replace(/^['"]|['"]$/g, '').toLowerCase().replace(/^\+\./, '').replace(/^\./, '');
  if (!value || SKIP.test(value.toUpperCase())) return null;
  value = value.split('/')[0];
  return DOMAIN_RE.test(value) ? value : null;
}

function parseRuntime(file) {
  const text = fs.readFileSync(file, 'utf8');
  const domains = new Map(); // domain -> Set(source)
  const explicitTarget = new Map();
  const providerTarget = new Map();
  let defaultTarget = 'MATCH';
  let inRules = false;

  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (line.startsWith('rules:')) { inRules = true; continue; }
    if (!inRules) continue;

    let match = line.match(/^-\s+(DOMAIN-SUFFIX|DOMAIN),([^,\s]+),([^,\s]+)/);
    if (match) {
      const domain = normalize(match[2]);
      if (domain) {
        explicitTarget.set(domain, match[3]);
        addSource(domains, domain, 'rule:' + match[3]);
      }
      continue;
    }
    match = line.match(/^-\s+RULE-SET,([^,\s]+),([^,\s]+)/);
    if (match && !providerTarget.has(match[1])) {
      providerTarget.set(match[1], match[2]);
      continue;
    }
    match = line.match(/^-\s+MATCH,([^,\s]+)/);
    if (match) defaultTarget = match[1];
  }
  return { domains, explicitTarget, providerTarget, defaultTarget };
}

function addSource(map, domain, source) {
  if (!map.has(domain)) map.set(domain, new Set());
  map.get(domain).add(source);
}

function parseProviders(file) {
  const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/);
  const providers = new Map();
  let inSection = false;
  let current = null;
  for (const line of lines) {
    if (line.startsWith('rule-providers:')) { inSection = true; continue; }
    if (inSection && line && !/^[\s-]/.test(line)) break;
    if (!inSection) continue;
    let match = line.match(/^\s{2}([A-Za-z0-9_-]+):\s*$/);
    if (match) { current = match[1]; continue; }
    match = line.match(/^\s{4}path:\s*(\S+)/);
    if (match && current) providers.set(current, path.join(DATA, match[1].replace(/^\.\//, '')));
  }
  return providers;
}

function parseProviderFile(file) {
  const out = new Set();
  if (!fs.existsSync(file) || file.toLowerCase().endsWith('.mrs')) return out;
  for (const raw of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    let line = raw.trim();
    if (!line || line === 'payload:') continue;
    if (line.startsWith('#')) continue;
    if (line.startsWith('-')) line = line.replace(/^-\s*/, '').replace(/^['"]|['"]$/g, '');
    const parts = line.split(',');
    const token = parts.length > 1 && /^(DOMAIN|DOMAIN-SUFFIX|DOMAIN-KEYWORD|HOST)/i.test(parts[0])
      ? parts[parts.length - 1]
      : line;
    const domain = normalize(token);
    if (domain) out.add(domain);
  }
  return out;
}

function parsePlainList(file) {
  const out = new Set();
  if (!fs.existsSync(file)) return out;
  for (const raw of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const match = line.match(/^(domain|full):(.+)$/);
    const domain = normalize(match ? match[2] : line);
    if (domain) out.add(domain);
  }
  return out;
}

function buildCatalog() {
  const { domains, explicitTarget, providerTarget, defaultTarget } = parseRuntime(RUNTIME);
  const providers = parseProviders(RUNTIME);
  const providerDomains = new Map();

  for (const [name, file] of providers) {
    const found = parseProviderFile(file);
    providerDomains.set(name, found);
    const target = providerTarget.get(name);
    if (target) for (const domain of found) addSource(domains, domain, 'set:' + name);
  }
  for (const [name, file] of Object.entries(LIST_FILES)) {
    const found = parsePlainList(file);
    const bucket = providerDomains.get(name) ?? new Set();
    for (const domain of found) {
      bucket.add(domain);
      addSource(domains, domain, 'list:' + name);
    }
    providerDomains.set(name, bucket);
  }

  const rows = [];
  for (const domain of [...domains.keys()].sort()) {
    const sources = [...domains.get(domain)].sort();
    let target = explicitTarget.get(domain);
    if (!target) {
      for (const source of sources) {
        if (source.startsWith('set:') && providerTarget.has(source.slice(4))) {
          target = providerTarget.get(source.slice(4));
          break;
        }
      }
    }
    if (!target) {
      for (const source of sources) {
        if (source.startsWith('list:')) {
          target = providerTarget.get(source.slice(5)) ?? 'DIRECT';
          break;
        }
      }
    }
    if (!target || target === 'MATCH') target = defaultTarget === 'MATCH' ? 'MATCH' : defaultTarget;
    rows.push({ domain, sources, target });
  }
  return { rows, providerDomains, providerTarget, defaultTarget };
}

function probe(domains, useProxy, threads, timeout) {
  const results = new Map();
  const HALF = Math.ceil(domains.length / 2);
  const chunkSize = 300;
  for (let start = 0; start < domains.length; start += chunkSize) {
    const chunk = domains.slice(start, start + chunkSize);
    const args = ['--parallel', '--parallel-max', String(threads),
      '--connect-timeout', String(timeout), '--max-time', String(timeout),
      '-s', '-w', '%{url_effective}\t%{http_code}\t%{time_total}\n',
      '-A', UA];
    if (useProxy) args.push('-x', PROXY);
    else args.push('--noproxy', '*');
    for (const domain of chunk) args.push('-o', 'NUL', 'https://' + domain + '/');
    const proc = spawnSync('curl.exe', args, { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
    for (const line of (proc.stdout ?? '').split(/\r?\n/)) {
      const match = line.match(/^https:\/\/([^\s/]+)/);
      if (!match) continue;
      const parts = line.split('\t');
      if (parts.length >= 3) results.set(match[1], [parts[1], parts[2]]);
    }
    if (process.stdout.isTTY) process.stdout.write(`\r  ${Math.min(start + chunkSize, domains.length)}/${domains.length}`);
  }
  return results;
}

function reach(entry) {
  return Boolean(entry) && entry[0] !== '000' && entry[0] !== '';
}

function ok(entry) {
  return reach(entry) && '23'.includes(entry[0][0]);
}

function guard(entry) {
  return Boolean(entry) && ['401', '403', '405', '429', '451', '999'].includes(entry[0]);
}

function verdict(direct, proxy) {
  const directReach = reach(direct);
  const proxyReach = reach(proxy);
  if (directReach && proxyReach) {
    if (guard(direct) && guard(proxy)) return 'guard-both';
    if (guard(direct)) return 'guard-direct';
    if (guard(proxy)) return 'guard-proxy';
    return 'both';
  }
  if (directReach) return guard(direct) ? 'guard-only' : 'direct-only';
  if (proxyReach) return guard(proxy) ? 'guard-only' : 'proxy-only';
  return 'fail';
}

function median(rows, field) {
  const values = [];
  for (const row of rows) {
    const entry = row[field];
    if (entry && entry[0] !== '000' && entry[0] !== '') {
      const value = Number(entry[1]);
      if (Number.isFinite(value)) values.push(value);
    }
  }
  if (!values.length) return '—';
  values.sort((a, b) => a - b);
  return values[Math.floor(values.length / 2)].toFixed(3);
}

function writeOutputs(rows, threads, timeout, note) {
  fs.mkdirSync(path.dirname(OUT_CSV), { recursive: true });
  const escape = (value) => `"${String(value ?? '').replaceAll('"', '""')}"`;
  const lines = ['domain,sources,target,verdict,proxy_code,proxy_sec,direct_code,direct_sec'];
  for (const row of rows) {
    lines.push([
      row.domain, escape(row.sources), row.target, row.verdict,
      row.proxy?.[0] ?? '000', row.proxy?.[1] ?? '',
      row.direct?.[0] ?? '000', row.direct?.[1] ?? '',
    ].join(','));
  }
  fs.writeFileSync(OUT_CSV, lines.join('\r\n') + '\r\n', 'utf8');

  const groups = new Map();
  for (const row of rows) {
    for (const source of row.sources) {
      if (!groups.has(source)) groups.set(source, []);
      groups.get(source).push(row);
    }
  }

  const md = [`# Аудит маршрутов Mini (${rows.length} доменов)`, '',
    note,
    '',
    '| источник | доменов | current | direct жив | proxy жив | guard direct | both | fail | мед. direct, с | мед. proxy, с |',
    '|---|---|---|---|---|---|---|---|---|---|'];
  for (const name of [...groups.keys()].sort()) {
    const subset = groups.get(name);
    const count = (value) => subset.filter((row) => row.verdict === value).length;
    const directLive = subset.filter((row) => ['both', 'direct-only', 'guard-proxy'].includes(row.verdict)).length;
    const proxyLive = subset.filter((row) => ['both', 'proxy-only', 'guard-direct'].includes(row.verdict)).length;
    const targets = [...new Set(subset.map((row) => row.target))].sort().join(',');
    md.push(`| ${name} | ${subset.length} | ${targets} | ${directLive} | ${proxyLive} | ${count('guard-direct')} | ${count('both')} | ${count('fail')} | ${median(subset, 'direct')} | ${median(subset, 'proxy')} |`);
  }
  fs.writeFileSync(OUT_MD, md.join('\n') + '\n', 'utf8');
  console.log('report: ' + OUT_MD);
  for (const line of md.slice(4)) console.log(line);
}

function loadCsv() {
  const map = new Map();
  if (!fs.existsSync(OUT_CSV)) return map;
  for (const line of fs.readFileSync(OUT_CSV, 'utf8').split(/\r?\n/).slice(1)) {
    if (!line.trim()) continue;
    const parts = line.match(/^([^,]+),(".*?"|[^,]*),([^,]+),([^,]+),([^,]+),([^,]*),([^,]+),([^,]*)$/);
    if (!parts) continue;
    map.set(parts[1], {
      proxy: parts[5] === '000' ? null : [parts[5], parts[6]],
      direct: parts[7] === '000' ? null : [parts[7], parts[8]],
    });
  }
  return map;
}

function main() {
  if (!fs.existsSync(RUNTIME)) {
    console.error('runtime.yaml not found: ' + RUNTIME);
    process.exit(2);
  }
  const threads = Number(arg('--threads', '32'));
  const timeout = Number(arg('--timeout', '6'));
  const { rows, providerDomains, providerTarget, defaultTarget } = buildCatalog();

  console.log(`catalog: ${rows.length} unique domains (default target: ${defaultTarget})`);
  for (const name of [...providerDomains.keys()].sort()) {
    console.log(`  ${name.padEnd(24)} ${String(providerDomains.get(name).size).padStart(5)}  target=${providerTarget.get(name) ?? '-'}`);
  }
  if (flag('--catalog-only')) return;

  if (flag('--recheck')) {
    const saved = loadCsv();
    const pending = rows.filter((row) => {
      const old = saved.get(row.domain);
      return !old || !old.proxy || !old.direct;
    });
    console.log(`recheck: ${pending.length} domains with missing probes`);
    const list = pending.map((row) => row.domain);
    console.log('rechecking proxy (8 threads, 8s)...');
    const proxy = probe(list, true, 8, 8);
    console.log('rechecking direct...');
    const direct = probe(list, false, 8, 8);
    for (const row of rows) {
      const old = saved.get(row.domain);
      row.proxy = (old && old.proxy) || proxy.get(row.domain) || null;
      row.direct = (old && old.direct) || direct.get(row.domain) || null;
      row.verdict = verdict(row.direct, row.proxy);
    }
    writeOutputs(rows, 8, 8, 'Замер: быстрый проход + повторная проверка «мёртвых» доменов (8 потоков, таймаут 8 с).');
    return;
  }

  const domains = rows.map((row) => row.domain);
  console.log(`probing proxy (${threads} threads, ${timeout}s)...`);
  const proxy = probe(domains, true, threads, timeout);
  console.log(`proxy answered for ${proxy.size}`);
  console.log('probing direct...');
  const direct = probe(domains, false, threads, timeout);
  console.log(`direct answered for ${direct.size}`);

  for (const row of rows) {
    row.proxy = proxy.get(row.domain) ?? null;
    row.direct = direct.get(row.domain) ?? null;
    row.verdict = verdict(row.direct, row.proxy);
  }

  writeOutputs(rows, threads, timeout,
    `Замер: curl напрямую и через 127.0.0.1:7890 (текущие правила), таймаут ${timeout} с, потоков ${threads}.`);
}

main();
