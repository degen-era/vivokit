import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const asarScript = path.join(repoRoot, 'scripts', 'asar.mjs');

function run(...args) {
  return execFileSync(process.execPath, [asarScript, ...args], { encoding: 'utf8' });
}

function makeFixture() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'vivokit-asar-'));
  const src = path.join(dir, 'src');
  fs.mkdirSync(path.join(src, 'sub'), { recursive: true });
  fs.writeFileSync(path.join(src, 'hello.txt'), 'hello asar\n');
  fs.writeFileSync(path.join(src, 'empty.bin'), Buffer.alloc(0));
  fs.writeFileSync(path.join(src, 'sub', 'unpacked.bin'), Buffer.from([1, 2, 3, 4]));
  return { dir, src };
}

test('pack -> verify -> list -> extract round trip', () => {
  const { dir, src } = makeFixture();
  try {
    const out = path.join(dir, 'out.asar');
    run('pack', src, out, '--unpack', 'sub/unpacked.bin');
    assert.match(run('verify', out), /verified packed=2 no-integrity=0 unpacked=1 links=0 failed=0/);

    const listed = run('list', out);
    assert.match(listed, /P\s+11 hello\.txt/);
    assert.match(listed, /P\s+0 empty\.bin/);
    assert.match(listed, /U\s+4 sub\/unpacked\.bin/);
    assert.equal(fs.readFileSync(path.join(`${out}.unpacked`, 'sub', 'unpacked.bin')).toString('hex'), '01020304');

    const extracted = path.join(dir, 'extract');
    run('extract', out, extracted);
    assert.equal(fs.readFileSync(path.join(extracted, 'hello.txt'), 'utf8'), 'hello asar\n');
    assert.equal(fs.statSync(path.join(extracted, 'empty.bin')).size, 0);
    assert.equal(fs.existsSync(path.join(extracted, 'sub', 'unpacked.bin')), false);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('integrity metadata matches SHA-256 of content and blocks', () => {
  const { dir, src } = makeFixture();
  try {
    const big = crypto.randomBytes(4 * 1024 * 1024 + 17);
    fs.writeFileSync(path.join(src, 'big.bin'), big);
    const out = path.join(dir, 'out.asar');
    run('pack', src, out, '--unpack', 'sub/unpacked.bin');

    const fd = fs.openSync(out, 'r');
    const prefix = Buffer.alloc(16);
    fs.readSync(fd, prefix, 0, 16, 0);
    const headerSize = prefix.readUInt32LE(4);
    const jsonLen = prefix.readUInt32LE(12);
    const jsonBuf = Buffer.alloc(jsonLen);
    fs.readSync(fd, jsonBuf, 0, jsonLen, 16);
    fs.closeSync(fd);
    const header = JSON.parse(jsonBuf.toString('utf8'));
    const node = header.files['big.bin'];
    assert.equal(headerSize % 4, 0);
    assert.equal(node.integrity.algorithm, 'SHA256');
    assert.equal(node.integrity.hash, crypto.createHash('sha256').update(big).digest('hex'));
    assert.equal(node.integrity.blocks.length, 2);
    assert.equal(node.integrity.blocks[0], crypto.createHash('sha256').update(big.subarray(0, 4 * 1024 * 1024)).digest('hex'));
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('verify detects tampered content', () => {
  const { dir, src } = makeFixture();
  try {
    const out = path.join(dir, 'out.asar');
    run('pack', src, out);
    const fd = fs.openSync(out, 'r+');
    const size = fs.fstatSync(fd).size;
    fs.writeSync(fd, Buffer.from('X'), 0, 1, size - 1);
    fs.closeSync(fd);
    assert.throws(() => run('verify', out), /FAIL integrity/);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
