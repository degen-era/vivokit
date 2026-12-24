#!/usr/bin/env node
// Minimal, dependency-free Electron ASAR reader/packer.
// Uses only Node.js built-ins so the repository needs no npm install step.
//
// Commands:
//   node scripts/asar.mjs list   <archive.asar> [--json] [--filter <prefix>]
//   node scripts/asar.mjs stats  <archive.asar> [--depth <n>] [--json]
//   node scripts/asar.mjs verify <archive.asar>
//   node scripts/asar.mjs extract <archive.asar> <outDir> [--filter <prefix>] [--force]
//   node scripts/asar.mjs pack   <srcDir> <out.asar> [--unpack "<glob,glob>"] [--unpack-file <list.txt>] [--force]
//
// All commands are read-only unless an output path is explicitly given.

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const BLOCK_SIZE = 4 * 1024 * 1024;

function align4(n) {
  return (n + 3) & ~3;
}

function readArchiveHeader(archivePath) {
  const fd = fs.openSync(archivePath, 'r');
  try {
    const stat = fs.fstatSync(fd);
    const prefix = Buffer.alloc(16);
    const read = fs.readSync(fd, prefix, 0, 16, 0);
    if (read < 16) throw new Error(`Not an asar archive (too small): ${archivePath}`);
    const sizeOfSize = prefix.readUInt32LE(0);
    const headerPickleSize = prefix.readUInt32LE(4);
    const payloadSize = prefix.readUInt32LE(8);
    const jsonLength = prefix.readUInt32LE(12);
    if (sizeOfSize !== 4) throw new Error(`Unexpected asar prefix (${sizeOfSize})`);
    if (headerPickleSize < 8 || payloadSize !== headerPickleSize - 4) {
      throw new Error('Unexpected asar pickle sizes');
    }
    if (jsonLength > payloadSize - 4) throw new Error('Invalid asar JSON length');
    const jsonBuf = Buffer.alloc(jsonLength);
    fs.readSync(fd, jsonBuf, 0, jsonLength, 16);
    const header = JSON.parse(jsonBuf.toString('utf8'));
    const dataOffset = 8 + headerPickleSize;
    if (dataOffset > stat.size) throw new Error('Asar data offset beyond end of file');
    return { header, dataOffset, fileSize: stat.size };
  } finally {
    fs.closeSync(fd);
  }
}

function walkFiles(header) {
  const out = [];
  function walk(node, prefix) {
    const entries = node.files || {};
    for (const name of Object.keys(entries).sort()) {
      const entry = entries[name];
      const rel = prefix ? `${prefix}/${name}` : name;
      if (entry.files) walk(entry, rel);
      else out.push({ path: rel, node: entry });
    }
  }
  walk(header, '');
  return out;
}

function lookup(header, rel) {
  const parts = rel.split('/');
  let node = header;
  for (const part of parts) {
    node = node.files && node.files[part];
    if (!node) return null;
  }
  return node;
}

function hashFileRange(fd, offset, size) {
  const blockHashes = [];
  const whole = crypto.createHash('sha256');
  let remaining = size;
  let pos = offset;
  while (remaining > 0) {
    const want = Math.min(BLOCK_SIZE, remaining);
    const buf = Buffer.allocUnsafe(want);
    let got = 0;
    while (got < want) {
      const n = fs.readSync(fd, buf, got, want - got, pos + got);
      if (n === 0) throw new Error('Unexpected EOF while hashing asar entry');
      got += n;
    }
    blockHashes.push(crypto.createHash('sha256').update(buf).digest('hex'));
    whole.update(buf);
    pos += want;
    remaining -= want;
  }
  if (size === 0) blockHashes.length = 0;
  return {
    algorithm: 'SHA256',
    hash: whole.digest('hex'),
    blockSize: BLOCK_SIZE,
    blocks: blockHashes,
  };
}

function integrityForBuffer(buf) {
  const blocks = [];
  for (let off = 0; off < buf.length; off += BLOCK_SIZE) {
    blocks.push(crypto.createHash('sha256').update(buf.subarray(off, off + BLOCK_SIZE)).digest('hex'));
  }
  return {
    algorithm: 'SHA256',
    hash: crypto.createHash('sha256').update(buf).digest('hex'),
    blockSize: BLOCK_SIZE,
    blocks,
  };
}

function integrityForFile(absPath) {
  const fd = fs.openSync(absPath, 'r');
  try {
    return hashFileRange(fd, 0, fs.fstatSync(fd).size);
  } finally {
    fs.closeSync(fd);
  }
}

function formatBytes(n) {
  if (n >= 1024 ** 3) return `${(n / 1024 ** 3).toFixed(2)} GiB`;
  if (n >= 1024 ** 2) return `${(n / 1024 ** 2).toFixed(1)} MiB`;
  if (n >= 1024) return `${(n / 1024).toFixed(1)} KiB`;
  return `${n} B`;
}

function parseArgs(argv) {
  const positional = [];
  const opts = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const key = a.slice(2);
      const next = argv[i + 1];
      if (next === undefined || next.startsWith('--')) opts[key] = true;
      else {
        opts[key] = next;
        i++;
      }
    } else positional.push(a);
  }
  return { positional, opts };
}

function cmdList(archivePath, opts) {
  const { header } = readArchiveHeader(archivePath);
  const files = walkFiles(header).filter((f) => !opts.filter || f.path.startsWith(opts.filter));
  if (opts.json) {
    console.log(JSON.stringify(files.map((f) => ({ path: f.path, ...f.node })), null, 2));
    return;
  }
  for (const f of files) {
    const kind = f.node.link ? 'L' : f.node.unpacked ? 'U' : 'P';
    console.log(`${kind} ${String(f.node.size ?? 0).padStart(10)} ${f.path}`);
  }
  console.error(`# ${files.length} entries`);
}

function cmdStats(archivePath, opts) {
  const { header } = readArchiveHeader(archivePath);
  const depth = Number(opts.depth || 1);
  const groups = new Map();
  let total = 0;
  for (const { path: rel, node } of walkFiles(header)) {
    const parts = rel.split('/');
    const key = parts.length <= depth ? rel : parts.slice(0, depth).join('/');
    const size = Number(node.size || 0);
    total += size;
    const g = groups.get(key) || { key, size: 0, count: 0, unpackedSize: 0, unpackedCount: 0 };
    g.size += size;
    g.count += 1;
    if (node.unpacked) {
      g.unpackedSize += size;
      g.unpackedCount += 1;
    }
    groups.set(key, g);
  }
  const rows = [...groups.values()].sort((a, b) => b.size - a.size);
  if (opts.json) {
    console.log(JSON.stringify({ total, depth, groups: rows }, null, 2));
    return;
  }
  console.log(`total: ${formatBytes(total)} (${total} bytes), entries in header: ${walkFiles(header).length}`);
  console.log('        size       packed-size  count  path');
  for (const r of rows) {
    const packed = r.size - r.unpackedSize;
    console.log(`${formatBytes(r.size).padStart(12)} ${formatBytes(packed).padStart(12)} ${String(r.count).padStart(7)}  ${r.key}`);
  }
}

function cmdVerify(archivePath) {
  const { header, dataOffset, fileSize } = readArchiveHeader(archivePath);
  const fd = fs.openSync(archivePath, 'r');
  let checked = 0;
  let failed = 0;
  let noIntegrity = 0;
  let unpacked = 0;
  let links = 0;
  try {
    for (const { path: rel, node } of walkFiles(header)) {
      if (node.link) {
        links++;
        continue;
      }
      if (node.unpacked) {
        unpacked++;
        continue;
      }
      const offset = Number(node.offset);
      const size = Number(node.size);
      if (!Number.isFinite(offset) || !Number.isFinite(size) || offset < 0 || dataOffset + offset + size > fileSize) {
        console.error(`FAIL bounds: ${rel}`);
        failed++;
        continue;
      }
      const actual = hashFileRange(fd, dataOffset + offset, size);
      const expected = node.integrity;
      if (!expected) {
        noIntegrity++;
        continue;
      }
      if (expected.algorithm !== 'SHA256' || expected.hash !== actual.hash ||
          !Array.isArray(expected.blocks) ||
          expected.blocks.length !== actual.blocks.length ||
          expected.blocks.some((b, i) => b !== actual.blocks[i])) {
        console.error(`FAIL integrity: ${rel}`);
        failed++;
      }
      checked++;
    }
  } finally {
    fs.closeSync(fd);
  }
  console.log(`verified packed=${checked} no-integrity=${noIntegrity} unpacked=${unpacked} links=${links} failed=${failed}`);
  if (failed > 0) process.exitCode = 1;
}

function copyRange(fd, start, size, destPath) {
  const tmp = `${destPath}.tmp-${process.pid}`;
  const out = fs.openSync(tmp, 'w');
  try {
    let remaining = size;
    let pos = start;
    const buf = Buffer.allocUnsafe(Math.min(BLOCK_SIZE, Math.max(size, 1)));
    while (remaining > 0) {
      const want = Math.min(buf.length, remaining);
      const got = fs.readSync(fd, buf, 0, want, pos);
      if (got === 0) throw new Error('Unexpected EOF while extracting');
      fs.writeSync(out, buf, 0, got);
      pos += got;
      remaining -= got;
    }
  } finally {
    fs.closeSync(out);
  }
  fs.renameSync(tmp, destPath);
}

function cmdExtract(archivePath, outDir, opts) {
  if (!outDir) throw new Error('extract requires <outDir>');
  const { header, dataOffset } = readArchiveHeader(archivePath);
  const files = walkFiles(header).filter((f) => {
    if (opts.filter && !f.path.startsWith(opts.filter)) return false;
    return !f.node.link && !f.node.unpacked;
  });
  if (fs.existsSync(outDir) && !opts.force) {
    const existing = fs.readdirSync(outDir);
    if (existing.length > 0) throw new Error(`Output directory exists and is not empty: ${outDir} (use --force to overwrite)`);
  }
  fs.mkdirSync(outDir, { recursive: true });
  const fd = fs.openSync(archivePath, 'r');
  let count = 0;
  try {
    for (const { path: rel, node } of files) {
      const dest = path.join(outDir, ...rel.split('/'));
      fs.mkdirSync(path.dirname(dest), { recursive: true });
      if (fs.existsSync(dest) && !opts.force) {
        const st = fs.statSync(dest);
        if (st.size !== Number(node.size)) throw new Error(`Refusing to overwrite different file: ${dest}`);
        count++;
        continue;
      }
      copyRange(fd, dataOffset + Number(node.offset), Number(node.size), dest);
      count++;
    }
  } finally {
    fs.closeSync(fd);
  }
  console.log(`extracted packed files: ${count} -> ${outDir}`);
}

function globToRegex(glob) {
  let re = '^';
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    if (c === '*') {
      if (glob[i + 1] === '*') {
        re += '.*';
        i++;
        if (glob[i + 1] === '/') i++;
      } else re += '[^/]*';
    } else if (c === '?') re += '[^/]';
    else re += c.replace(/[.+^${}()|[\]\\]/g, '\\$&');
  }
  return new RegExp(re + '$');
}

function cmdPack(srcDir, outAsar, opts) {
  if (!outAsar) throw new Error('pack requires <out.asar>');
  if (!fs.existsSync(srcDir) || !fs.statSync(srcDir).isDirectory()) throw new Error(`Not a directory: ${srcDir}`);
  if (fs.existsSync(outAsar) && !opts.force) throw new Error(`Output exists: ${outAsar} (use --force to overwrite)`);
  if (fs.existsSync(`${outAsar}.unpacked`) && !opts.force) {
    throw new Error(`Unpacked output dir exists: ${outAsar}.unpacked (use --force to overwrite)`);
  }
  const patternStrings = String(opts.unpack || '').split(',').map((s) => s.trim()).filter(Boolean);
  if (opts['unpack-file']) {
    const lines = fs.readFileSync(opts['unpack-file'], 'utf8').split(/\r?\n/).map((s) => s.trim()).filter(Boolean);
    patternStrings.push(...lines);
  }
  const unpackPatterns = patternStrings.map(globToRegex);
  const unpackDir = `${outAsar}.unpacked`;
  let outHeader = { files: {} };
  const dataTmpPath = `${outAsar}.data-${process.pid}.tmp`;
  fs.mkdirSync(path.dirname(path.resolve(outAsar)), { recursive: true });
  const dataFd = fs.openSync(dataTmpPath, 'w');
  let offset = 0;
  let packedCount = 0;
  let unpackedCount = 0;
  let sawUnpacked = false;

  function addFile(absPath, rel) {
    const size = fs.statSync(absPath).size;
    const isUnpacked = unpackPatterns.some((r) => r.test(rel));
    if (isUnpacked) {
      sawUnpacked = true;
      const dest = path.join(unpackDir, ...rel.split('/'));
      fs.mkdirSync(path.dirname(dest), { recursive: true });
      fs.copyFileSync(absPath, dest);
      unpackedCount++;
      return { size, integrity: integrityForFile(absPath), unpacked: true };
    }
    const buf = fs.readFileSync(absPath);
    fs.writeSync(dataFd, buf);
    const entry = { size, integrity: integrityForBuffer(buf), offset: String(offset) };
    offset += buf.length;
    packedCount++;
    return entry;
  }

  function walk(absDir, relDir) {
    const names = fs.readdirSync(absDir).sort();
    const files = {};
    for (const name of names) {
      const abs = path.join(absDir, name);
      const rel = relDir ? `${relDir}/${name}` : name;
      const st = fs.lstatSync(abs);
      if (st.isSymbolicLink()) throw new Error(`Symlinks are not supported: ${abs}`);
      if (st.isDirectory()) files[name] = { files: walk(abs, rel) };
      else if (st.isFile()) files[name] = addFile(abs, rel);
    }
    return files;
  }

  try {
    outHeader.files = walk(srcDir, '');
    fs.closeSync(dataFd);
    const json = Buffer.from(JSON.stringify(outHeader), 'utf8');
    const pad = (4 - (json.length % 4)) % 4;
    const payloadSize = 4 + json.length + pad;
    const headerPickleSize = 4 + payloadSize;
    const prefix = Buffer.alloc(16);
    prefix.writeUInt32LE(4, 0);
    prefix.writeUInt32LE(headerPickleSize, 4);
    prefix.writeUInt32LE(payloadSize, 8);
    prefix.writeUInt32LE(json.length, 12);
    const tmpOut = `${outAsar}.tmp-${process.pid}`;
    const out = fs.openSync(tmpOut, 'w');
    try {
      fs.writeSync(out, prefix);
      fs.writeSync(out, json);
      if (pad) fs.writeSync(out, Buffer.alloc(pad));
      const srcFd = fs.openSync(dataTmpPath, 'r');
      try {
        const buf = Buffer.allocUnsafe(BLOCK_SIZE);
        let pos = 0;
        for (;;) {
          const n = fs.readSync(srcFd, buf, 0, buf.length, pos);
          if (n === 0) break;
          fs.writeSync(out, buf, 0, n);
          pos += n;
        }
      } finally {
        fs.closeSync(srcFd);
      }
    } finally {
      fs.closeSync(out);
    }
    fs.renameSync(tmpOut, outAsar);
    const leftoverUnpacked = fs.existsSync(unpackDir) && !sawUnpacked;
    if (leftoverUnpacked) {
      console.error(`warning: unpack dir exists but no files matched --unpack: ${unpackDir}`);
    }
    console.log(`packed ${packedCount} files, unpacked ${unpackedCount} -> ${outAsar} (${headerPickleSize} byte header)`);
  } finally {
    try { fs.closeSync(dataFd); } catch { /* already closed */ }
    try { fs.unlinkSync(dataTmpPath); } catch { /* best effort temp cleanup */ }
  }
}

const { positional, opts } = parseArgs(process.argv.slice(2));
const cmd = positional[0];
try {
  if (cmd === 'list') cmdList(positional[1], opts);
  else if (cmd === 'stats') cmdStats(positional[1], opts);
  else if (cmd === 'verify') cmdVerify(positional[1]);
  else if (cmd === 'extract') cmdExtract(positional[1], positional[2], opts);
  else if (cmd === 'pack') cmdPack(positional[1], positional[2], opts);
  else {
    console.error('usage: node scripts/asar.mjs <list|stats|verify|extract|pack> ...');
    process.exitCode = 2;
  }
} catch (err) {
  console.error(`error: ${err.message}`);
  process.exitCode = 1;
}
