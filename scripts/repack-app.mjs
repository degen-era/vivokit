#!/usr/bin/env node
// Repack resources/app.asar from the slimmed build tree, apply manifest.asar
// prune rules, drop stale unpacked header entries, patch ELECTRONASARINTEGRITY
// in pcsuite.exe, and optionally materialize a final runnable directory.
//
// Default is to generate into work/repacked (and optionally work/slim-final).
// Nothing in work/build is modified. Existing generated outputs require --force.

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const asarScript = path.join(repoRoot, 'scripts', 'asar.mjs');

function parseArgs(argv) {
  const opts = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const key = a.slice(2);
      const next = argv[i + 1];
      if (next === undefined || next.startsWith('--')) opts[key] = true;
      else { opts[key] = next; i++; }
    }
  }
  return opts;
}

const opts = parseArgs(process.argv.slice(2));
const buildDir = path.resolve(opts.build || path.join(repoRoot, 'work', 'build'));
const manifestPath = path.resolve(opts.manifest || path.join(repoRoot, 'slim', 'manifest.json'));
const stageDir = path.resolve(opts.stage || path.join(repoRoot, 'work', 'asar-stage'));
const outDir = path.resolve(opts.out || path.join(repoRoot, 'work', 'repacked'));
const finalDir = opts.final ? path.resolve(opts.final) : path.join(repoRoot, 'work', 'slim-final');
const force = Boolean(opts.force);

function die(msg) { console.error(`error: ${msg}`); process.exit(1); }
function formatMiB(n) { return `${(n / 1048576).toFixed(1)} MiB`; }
function sha256File(p) {
  const h = crypto.createHash('sha256');
  const fd = fs.openSync(p, 'r');
  const buf = Buffer.allocUnsafe(4 * 1024 * 1024);
  try {
    let pos = 0;
    for (;;) {
      const n = fs.readSync(fd, buf, 0, buf.length, pos);
      if (n === 0) break;
      h.update(buf.subarray(0, n));
      pos += n;
    }
  } finally { fs.closeSync(fd); }
  return h.digest('hex');
}

function asarHeaderSha256(archivePath) {
  const fd = fs.openSync(archivePath, 'r');
  try {
    const prefix = Buffer.alloc(16);
    fs.readSync(fd, prefix, 0, 16, 0);
    const jsonLength = prefix.readUInt32LE(12);
    const jsonBuf = Buffer.alloc(jsonLength);
    fs.readSync(fd, jsonBuf, 0, jsonLength, 16);
    return crypto.createHash('sha256').update(jsonBuf).digest('hex');
  } finally { fs.closeSync(fd); }
}

function assertFreshDir(dir, label) {
  if (fs.existsSync(dir)) {
    const entries = fs.readdirSync(dir);
    if (entries.length > 0) {
      if (!force) die(`${label} exists and is not empty: ${dir} (use --force to replace generated output)`);
      fs.rmSync(dir, { recursive: true, force: true });
    }
  }
  fs.mkdirSync(dir, { recursive: true });
}

function readArchiveHeader(archivePath) {
  const fd = fs.openSync(archivePath, 'r');
  try {
    const prefix = Buffer.alloc(16);
    if (fs.readSync(fd, prefix, 0, 16, 0) < 16) die(`not an asar archive: ${archivePath}`);
    const sizeOfSize = prefix.readUInt32LE(0);
    const headerPickleSize = prefix.readUInt32LE(4);
    const payloadSize = prefix.readUInt32LE(8);
    const jsonLength = prefix.readUInt32LE(12);
    if (sizeOfSize !== 4 || payloadSize !== headerPickleSize - 4) die('unexpected asar header layout');
    const jsonBuf = Buffer.alloc(jsonLength);
    fs.readSync(fd, jsonBuf, 0, jsonLength, 16);
    return { header: JSON.parse(jsonBuf.toString('utf8')), dataOffset: 8 + headerPickleSize };
  } finally { fs.closeSync(fd); }
}

function walkHeader(header) {
  const out = [];
  (function walk(node, prefix) {
    for (const name of Object.keys(node.files || {}).sort()) {
      const entry = node.files[name];
      const rel = prefix ? `${prefix}/${name}` : name;
      if (entry.files) walk(entry, rel);
      else out.push({ rel, node: entry });
    }
  })(header, '');
  return out;
}

function copyRange(fd, start, size, dest) {
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  const outFd = fs.openSync(dest, 'w');
  try {
    let remaining = size;
    let pos = start;
    const buf = Buffer.allocUnsafe(Math.min(4 * 1024 * 1024, Math.max(size, 1)));
    while (remaining > 0) {
      const want = Math.min(buf.length, remaining);
      const got = fs.readSync(fd, buf, 0, want, pos);
      if (got === 0) die('unexpected EOF while extracting asar entry');
      fs.writeSync(outFd, buf, 0, got);
      pos += got;
      remaining -= got;
    }
  } finally { fs.closeSync(outFd); }
}

function walkFiles(dir) {
  const out = [];
  (function walk(abs, rel) {
    for (const name of fs.readdirSync(abs).sort()) {
      const a = path.join(abs, name);
      const r = rel ? `${rel}/${name}` : name;
      const st = fs.lstatSync(a);
      if (st.isDirectory()) walk(a, r);
      else if (st.isFile()) out.push({ rel: r, abs: a, size: st.size });
    }
  })(dir, '');
  return out;
}

function removeEmptyDirs(dir) {
  let removed = 0;
  (function walk(abs) {
    const names = fs.readdirSync(abs);
    let kept = 0;
    for (const name of names) {
      const p = path.join(abs, name);
      if (fs.lstatSync(p).isDirectory()) {
        walk(p);
        if (fs.readdirSync(p).length === 0) { fs.rmdirSync(p); removed++; }
        else kept++;
      } else kept++;
    }
    return kept;
  })(dir);
  return removed;
}

function globToRegex(glob) {
  let re = '^';
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    if (c === '*') {
      if (glob[i + 1] === '*') {
        if (glob[i + 2] === '/') { re += '(?:.*/)?'; i += 2; } else { re += '.*'; i += 1; }
      } else re += '[^/]*';
    } else if (c === '?') re += '[^/]';
    else re += c.replace(/[.+^${}()|[\]\\]/g, '\\$&');
  }
  return new RegExp(re + '$');
}

function copyTreeFiltered(src, dest, skipRel) {
  let files = 0; let bytes = 0;
  for (const f of walkFiles(src)) {
    if (skipRel(f.rel)) continue;
    const out = path.join(dest, ...f.rel.split('/'));
    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.copyFileSync(f.abs, out);
    files++; bytes += f.size;
  }
  return { files, bytes };
}

try {
  if (!fs.existsSync(path.join(buildDir, 'resources', 'app.asar'))) die(`missing resources/app.asar under ${buildDir} (run apply-slim.ps1 -Apply first)`);
  if (!fs.existsSync(manifestPath)) die(`manifest not found: ${manifestPath}`);
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  const asarRules = manifest.asar;
  if (!asarRules || asarRules.status !== 'approved') die('manifest.asar is missing or not approved');

  const sourceAsar = path.join(buildDir, 'resources', 'app.asar');
  const sourceUnpacked = path.join(buildDir, 'resources', 'app.asar.unpacked');
  const { header, dataOffset } = readArchiveHeader(sourceAsar);
  const entries = walkHeader(header);
  const packed = entries.filter((e) => !e.node.unpacked && !e.node.link);
  const declaredUnpacked = entries.filter((e) => e.node.unpacked);

  assertFreshDir(stageDir, 'stage dir');
  const fd = fs.openSync(sourceAsar, 'r');
  try {
    for (const e of packed) copyRange(fd, dataOffset + Number(e.node.offset), Number(e.node.size), path.join(stageDir, ...e.rel.split('/')));
  } finally { fs.closeSync(fd); }

  const unpackedActual = fs.existsSync(sourceUnpacked) ? walkFiles(sourceUnpacked) : [];
  for (const f of unpackedActual) {
    const out = path.join(stageDir, ...f.rel.split('/'));
    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.copyFileSync(f.abs, out);
  }
  const unpackedSet = new Set(unpackedActual.map((f) => f.rel));

  // Prune rules
  const globRules = [];
  const exactRules = new Set();
  for (const rule of asarRules.prune || []) {
    if (rule.glob) globRules.push({ id: rule.id, rx: globToRegex(rule.glob) });
    for (const p of rule.paths || []) exactRules.add(p);
  }
  const localeRule = asarRules.rendererLocales;
  const keptLocales = new Set(localeRule ? localeRule.keep : []);
  const removedByRule = new Map();
  let removedCount = 0; let removedBytes = 0;

  function shouldRemove(rel) {
    if (localeRule) {
      const prefix = `${localeRule.path}/`;
      if (rel.startsWith(prefix)) {
        const seg = rel.slice(prefix.length).split('/')[0];
        if (!keptLocales.has(seg)) return 'trim-renderer-locales';
      }
    }
    for (const r of globRules) if (r.rx.test(rel)) return r.id;
    if (exactRules.has(rel)) return 'remove-exact';
    return null;
  }

  for (const f of walkFiles(stageDir)) {
    const rid = shouldRemove(f.rel);
    if (!rid) continue;
    fs.rmSync(f.abs);
    removedCount++; removedBytes += f.size;
    const cur = removedByRule.get(rid) || { files: 0, bytes: 0 };
    cur.files++; cur.bytes += f.size;
    removedByRule.set(rid, cur);
  }
  const emptyDirsRemoved = removeEmptyDirs(stageDir);

  // Guard: every local script/stylesheet referenced by top-level HTML entry
  // points (e.g. index.html loading app-modules-note.js directly) must exist.
  const htmlDir = path.join(stageDir, 'dist', 'electron');
  for (const htmlName of fs.existsSync(htmlDir) ? fs.readdirSync(htmlDir).filter((n) => n.endsWith('.html')) : []) {
    const html = fs.readFileSync(path.join(htmlDir, htmlName), 'utf8');
    const refs = new Set();
    for (const m of html.matchAll(/(?:src|href)\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))/gi)) {
      const ref = (m[1] || m[2] || m[3] || '').trim();
      if (!ref || /^(?:[a-z]+:|\/\/|#|data:)/i.test(ref) || ref.includes('${')) continue;
      refs.add(ref.replace(/^\.\//, '').split('?')[0].split('#')[0]);
    }
    const missing = [...refs].filter((ref) => !fs.existsSync(path.join(htmlDir, ...ref.split('/'))));
    if (missing.length > 0) die(`pruning broke ${htmlName}: missing referenced assets: ${missing.join(', ')}`);
  }

  // Apply literal GUI patch rules (login flow / hidden removed features) to staged files.
  const guiPatchStats = [];
  const guiPatchPath = path.join(repoRoot, 'slim', 'gui-patches.json');
  if (fs.existsSync(guiPatchPath)) {
    const patchConfig = JSON.parse(fs.readFileSync(guiPatchPath, 'utf8'));
    for (const rule of patchConfig.rules || []) {
      const target = path.join(stageDir, ...rule.file.split('/'));
      if (!fs.existsSync(target)) die(`GUI patch ${rule.id}: file missing: ${rule.file}`);
      let text = fs.readFileSync(target, 'utf8');
      let count;
      if (rule.regex) {
        const cntFlags = (rule.flags || '').includes('g') ? (rule.flags || '') : ((rule.flags || '') + 'g');
        count = [...text.matchAll(new RegExp(rule.find, cntFlags))].length;
      } else {
        count = text.split(rule.find).length - 1;
      }
      if (count === 0) die(`GUI patch ${rule.id}: target text not found in ${rule.file}`);
      if (!rule.all && count > 1) die(`GUI patch ${rule.id}: expected 1 match, found ${count} in ${rule.file}`);
      if (rule.regex) {
        let flags = rule.flags || '';
        if (rule.all && !flags.includes('g')) flags += 'g';
        text = text.replace(new RegExp(rule.find, flags), rule.replace);
      } else {
        text = rule.all ? text.split(rule.find).join(rule.replace) : text.replace(rule.find, rule.replace);
      }
      fs.writeFileSync(target, text, 'utf8');
      if (target.endsWith('.js')) {
        const chk = spawnSync(process.execPath, ['--check', target], { encoding: 'utf8' });
        if (chk.status !== 0) die(`GUI patch ${rule.id}: patched ${rule.file} failed syntax check: ${chk.stderr}`);
      }
      guiPatchStats.push({ id: rule.id, file: rule.file, matches: count });
      console.log(`applied GUI patch ${rule.id} (${rule.file}, ${count} match${count === 1 ? '' : 'es'})`);
    }
  }

  // Keep only unpacked files that still exist in staging.
  const unpackedList = unpackedActual.map((f) => f.rel).filter((rel) => fs.existsSync(path.join(stageDir, ...rel.split('/')))).sort();
  assertFreshDir(outDir, 'out dir');
  const outAsar = path.join(outDir, 'resources', 'app.asar');
  const unpackListPath = path.join(outDir, '..', `${path.basename(outDir)}.unpack-list.txt`);
  fs.writeFileSync(unpackListPath, unpackedList.join('\n') + '\n', 'utf8');

  console.log(`staging extracted: ${packed.length} packed + ${unpackedActual.length} actual unpacked files`);
  console.log(`pruned: ${removedCount} files, ${formatMiB(removedBytes)}, empty dirs removed: ${emptyDirsRemoved}`);
  const pack = spawnSync(process.execPath, [asarScript, 'pack', stageDir, outAsar, '--unpack-file', unpackListPath, '--force'], { stdio: 'inherit' });
  if (pack.status !== 0) die('asar pack failed');
  const verify = spawnSync(process.execPath, [asarScript, 'verify', outAsar], { stdio: 'inherit' });
  if (verify.status !== 0) die('repacked asar verification failed');

  // Electron's ELECTRONASARINTEGRITY stores SHA-256 over the raw JSON header,
  // not over the whole archive file.
  const oldAsarIntegrity = asarHeaderSha256(sourceAsar);
  const newAsarIntegrity = asarHeaderSha256(outAsar);
  const oldFileHash = sha256File(sourceAsar);
  const newFileHash = sha256File(outAsar);
  const exeSrc = path.join(buildDir, 'pcsuite.exe');
  const exeOut = path.join(outDir, 'pcsuite.exe');
  const exeBuf = fs.readFileSync(exeSrc);
  const oldNeedle = Buffer.from(oldAsarIntegrity, 'ascii');
  const newNeedle = Buffer.from(newAsarIntegrity, 'ascii');
  let replaced = 0;
  for (let pos = exeBuf.indexOf(oldNeedle); pos !== -1; pos = exeBuf.indexOf(oldNeedle, pos + newNeedle.length)) {
    newNeedle.copy(exeBuf, pos);
    replaced++;
  }
  if (replaced === 0) die('old ASAR header hash not found in pcsuite.exe (ELECTRONASARINTEGRITY patch failed)');
  fs.writeFileSync(exeOut, exeBuf);
  console.log(`asar file sha256   : ${oldFileHash} -> ${newFileHash}`);
  console.log(`asar header sha256 : ${oldAsarIntegrity} -> ${newAsarIntegrity}`);
  console.log(`patched ELECTRONASARINTEGRITY occurrences in pcsuite.exe: ${replaced}`);

  const newHeaderInfo = readArchiveHeader(outAsar);
  assertFreshDir(finalDir, 'final dir');
  copyTreeFiltered(buildDir, finalDir, (rel) =>
    rel === 'resources/app.asar' || rel === 'pcsuite.exe' || rel === 'resources/app.asar.unpacked' || rel.startsWith('resources/app.asar.unpacked/'));
  fs.mkdirSync(path.join(finalDir, 'resources'), { recursive: true });
  fs.copyFileSync(outAsar, path.join(finalDir, 'resources', 'app.asar'));
  fs.copyFileSync(exeOut, path.join(finalDir, 'pcsuite.exe'));
  if (fs.existsSync(`${outAsar}.unpacked`)) {
    fs.cpSync(`${outAsar}.unpacked`, path.join(finalDir, 'resources', 'app.asar.unpacked'), { recursive: true });
  }
  const finalFiles = walkFiles(finalDir);
  const report = {
    schema: 1,
    generatedAtUtc: new Date().toISOString(),
    buildDir,
    outDir,
    finalDir,
    sourceAsarFileSha256: oldFileHash,
    repackedAsarFileSha256: newFileHash,
    sourceAsarIntegrityHeaderSha256: oldAsarIntegrity,
    repackedAsarIntegrityHeaderSha256: newAsarIntegrity,
    asarSizeBefore: fs.statSync(sourceAsar).size,
    asarSizeAfter: fs.statSync(outAsar).size,
    headerEntriesBefore: entries.length,
    declaredUnpackedBefore: declaredUnpacked.length,
    actualUnpackedBefore: unpackedActual.length,
    headerEntriesAfter: walkHeader(newHeaderInfo.header).length,
    removedCount,
    removedBytes,
    removedByRule: Object.fromEntries(removedByRule),
    guiPatches: guiPatchStats,
    emptyDirsRemoved,
    integrityOccurrencesReplaced: replaced,
    finalTree: { files: finalFiles.length, bytes: finalFiles.reduce((a, b) => a + b.size, 0) },
  };
  const reportPath = `${outDir}.report.json`;
  fs.writeFileSync(reportPath, JSON.stringify(report, null, 2) + '\n', 'utf8');
  console.log(`materialized final tree: ${finalDir} (${report.finalTree.files} files, ${formatMiB(report.finalTree.bytes)})`);
  console.log(`report: ${reportPath}`);
} catch (err) {
  die(err && err.message ? err.message : String(err));
}
