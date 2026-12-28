#!/usr/bin/env node
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { parseDexRegisters, inspectApkRegisters } from './check_dex_registers.mjs';

function encodeUleb128(value) {
  const bytes = [];
  let v = value >>> 0;
  do {
    let b = v & 0x7f;
    v >>>= 7;
    if (v !== 0) b |= 0x80;
    bytes.push(b);
  } while (v !== 0);
  return Buffer.from(bytes);
}

function buildMinimalDex({ classDesc, methodName, registersSize, insSize, outsSize }) {
  // Strings: 0=classDesc, 1=methodName, 2="()V"
  const strs = [classDesc, methodName, '()V'];
  const stringDataChunks = [];
  for (const s of strs) {
    const utf = Buffer.from(s, 'utf8');
    stringDataChunks.push(Buffer.concat([encodeUleb128(s.length), utf, Buffer.from([0])]));
  }

  // Layout offsets:
  // 0x00..0x70: header (112 bytes)
  // 0x70: string_ids (3 * 4 = 12 bytes)
  // 0x7c: type_ids (2 * 4 = 8 bytes) -> type 0=classDesc, 1="V"
  // 0x84: proto_ids (1 * 12 = 12 bytes)
  // 0x90: method_ids (1 * 8 = 8 bytes)
  // 0x98: class_defs (1 * 32 = 32 bytes)
  // 0xb8: code_item (16 bytes, 4-byte aligned)
  // 0xc8: class_data (variable)
  // string_data follows after class_data
  const codeOff = 0xb8;
  const classDataOff = 0xc8;
  const classDataBuf = Buffer.concat([
    encodeUleb128(0), // static_fields_size
    encodeUleb128(0), // instance_fields_size
    encodeUleb128(1), // direct_methods_size
    encodeUleb128(0), // virtual_methods_size
    encodeUleb128(0), // method_idx_diff
    encodeUleb128(1), // access_flags (PUBLIC)
    encodeUleb128(codeOff), // code_off
  ]);

  let strOff = classDataOff + classDataBuf.length;
  const stringDataOffsets = [];
  for (const chunk of stringDataChunks) {
    stringDataOffsets.push(strOff);
    strOff += chunk.length;
  }

  const dex = Buffer.alloc(strOff);
  Buffer.from('dex\n035\0', 'ascii').copy(dex, 0);
  dex.writeUInt32LE(dex.length, 32); // file_size
  dex.writeUInt32LE(112, 36); // header_size
  dex.writeUInt32LE(0x12345678, 40); // endian_tag
  dex.writeUInt32LE(3, 56); // string_ids_size
  dex.writeUInt32LE(0x70, 60); // string_ids_off
  dex.writeUInt32LE(2, 64); // type_ids_size
  dex.writeUInt32LE(0x7c, 68); // type_ids_off
  dex.writeUInt32LE(1, 72); // proto_ids_size
  dex.writeUInt32LE(0x84, 76); // proto_ids_off
  dex.writeUInt32LE(1, 88); // method_ids_size
  dex.writeUInt32LE(0x90, 92); // method_ids_off
  dex.writeUInt32LE(1, 96); // class_defs_size
  dex.writeUInt32LE(0x98, 100); // class_defs_off

  // string_ids
  stringDataOffsets.forEach((off, idx) => dex.writeUInt32LE(off, 0x70 + idx * 4));
  // type_ids: 0 -> string 0 (classDesc), 1 -> string 2 ("()V" unused)
  dex.writeUInt32LE(0, 0x7c);
  dex.writeUInt32LE(2, 0x80);
  // method_ids: class_idx=0, proto_idx=0, name_idx=1
  dex.writeUInt16LE(0, 0x90);
  dex.writeUInt16LE(0, 0x92);
  dex.writeUInt32LE(1, 0x94);
  // class_defs: class_idx=0, class_data_off=classDataOff
  dex.writeUInt32LE(0, 0x98);
  dex.writeUInt32LE(classDataOff, 0x98 + 24);

  // code_item
  dex.writeUInt16LE(registersSize, codeOff);
  dex.writeUInt16LE(insSize, codeOff + 2);
  dex.writeUInt16LE(outsSize, codeOff + 4);

  classDataBuf.copy(dex, classDataOff);
  stringDataChunks.forEach((chunk, idx) => chunk.copy(dex, stringDataOffsets[idx]));
  return dex;
}

function buildMinimalZipWithDex(dexBuf) {
  const nameBuf = Buffer.from('classes.dex', 'utf8');
  const localHeader = Buffer.alloc(30);
  localHeader.writeUInt32LE(0x04034b50, 0);
  localHeader.writeUInt16LE(20, 4);
  localHeader.writeUInt16LE(0, 8); // STORED
  localHeader.writeUInt32LE(dexBuf.length, 18);
  localHeader.writeUInt32LE(dexBuf.length, 22);
  localHeader.writeUInt16LE(nameBuf.length, 26);

  const cdOffset = localHeader.length + nameBuf.length + dexBuf.length;
  const cdHeader = Buffer.alloc(46);
  cdHeader.writeUInt32LE(0x02014b50, 0);
  cdHeader.writeUInt16LE(0, 10); // STORED
  cdHeader.writeUInt32LE(dexBuf.length, 20);
  cdHeader.writeUInt32LE(dexBuf.length, 24);
  cdHeader.writeUInt16LE(nameBuf.length, 28);
  cdHeader.writeUInt32LE(0, 42); // localHeaderOffset

  const cdSize = cdHeader.length + nameBuf.length;
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(1, 8);
  eocd.writeUInt16LE(1, 10);
  eocd.writeUInt32LE(cdSize, 12);
  eocd.writeUInt32LE(cdOffset, 16);

  return Buffer.concat([localHeader, nameBuf, dexBuf, cdHeader, nameBuf, eocd]);
}

test('parseDexRegisters extracts registers_size and filters by package prefix', () => {
  const dex = buildMinimalDex({
    classDesc: 'Lcom/omnireader/feature/ui/reader/SampleHolder;',
    methodName: 'render',
    registersSize: 142,
    insSize: 4,
    outsSize: 8,
  });
  const matched = parseDexRegisters(dex, 'Lcom/omnireader/');
  assert.equal(matched.length, 1);
  assert.equal(matched[0].method, 'com.omnireader.feature.ui.reader.SampleHolder.render');
  assert.equal(matched[0].registersSize, 142);
  assert.equal(matched[0].insSize, 4);
  assert.equal(matched[0].outsSize, 8);

  const unmatched = parseDexRegisters(dex, 'Lcom/other/');
  assert.equal(unmatched.length, 0);
});

test('inspectApkRegisters reads classes.dex from APK/ZIP container', () => {
  const dex = buildMinimalDex({
    classDesc: 'Lcom/omnireader/app/Main;',
    methodName: 'onCreate',
    registersSize: 64,
    insSize: 2,
    outsSize: 3,
  });
  const tmpApk = path.join(os.tmpdir(), `omnireader_dex_test_${Date.now()}.apk`);
  fs.writeFileSync(tmpApk, buildMinimalZipWithDex(dex));
  try {
    const report = inspectApkRegisters(tmpApk, { packageName: 'com.omnireader', top: 5 });
    assert.equal(report.dexCount, 1);
    assert.equal(report.methodCount, 1);
    assert.equal(report.maxRegisters, 64);
    assert.equal(report.topMethods[0].method, 'com.omnireader.app.Main.onCreate');
  } finally {
    fs.rmSync(tmpApk, { force: true });
  }
});
