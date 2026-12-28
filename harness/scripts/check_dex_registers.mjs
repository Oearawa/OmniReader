#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

function readUleb128(buf, state) {
  let result = 0;
  let shift = 0;
  while (state.offset < buf.length) {
    const byte = buf[state.offset++];
    result |= (byte & 0x7f) << shift;
    if ((byte & 0x80) === 0) {
      return result >>> 0;
    }
    shift += 7;
  }
  throw new Error('Unexpected EOF while reading ULEB128');
}

function readMutf8String(buf, stringDataOff) {
  const state = { offset: stringDataOff };
  // Skip UTF-16 length ULEB128
  readUleb128(buf, state);
  let end = state.offset;
  while (end < buf.length && buf[end] !== 0) {
    end += 1;
  }
  return buf.subarray(state.offset, end).toString('utf8');
}

export function extractDexBuffersFromApk(apkBuf) {
  // Locate End of Central Directory (EOCD: 0x06054b50)
  let eocdOffset = -1;
  const minOffset = Math.max(0, apkBuf.length - 65557);
  for (let i = apkBuf.length - 22; i >= minOffset; i -= 1) {
    if (apkBuf.readUInt32LE(i) === 0x06054b50) {
      eocdOffset = i;
      break;
    }
  }
  if (eocdOffset < 0) {
    throw new Error('Invalid APK/ZIP: EOCD signature not found');
  }

  const totalEntries = apkBuf.readUInt16LE(eocdOffset + 10);
  const cdOffset = apkBuf.readUInt32LE(eocdOffset + 16);
  const dexFiles = [];

  let cursor = cdOffset;
  for (let i = 0; i < totalEntries; i += 1) {
    if (apkBuf.readUInt32LE(cursor) !== 0x02014b50) {
      throw new Error(`Invalid ZIP central directory signature at ${cursor}`);
    }
    const compressionMethod = apkBuf.readUInt16LE(cursor + 10);
    const compressedSize = apkBuf.readUInt32LE(cursor + 20);
    const fileNameLen = apkBuf.readUInt16LE(cursor + 28);
    const extraLen = apkBuf.readUInt16LE(cursor + 30);
    const commentLen = apkBuf.readUInt16LE(cursor + 32);
    const localHeaderOffset = apkBuf.readUInt32LE(cursor + 42);
    const fileName = apkBuf.subarray(cursor + 46, cursor + 46 + fileNameLen).toString('utf8');
    cursor += 46 + fileNameLen + extraLen + commentLen;

    if (!/^classes\d*\.dex$/.test(fileName)) {
      continue;
    }
    if (apkBuf.readUInt32LE(localHeaderOffset) !== 0x04034b50) {
      throw new Error(`Invalid ZIP local header signature for ${fileName}`);
    }
    const localNameLen = apkBuf.readUInt16LE(localHeaderOffset + 26);
    const localExtraLen = apkBuf.readUInt16LE(localHeaderOffset + 28);
    const dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen;
    const rawSlice = apkBuf.subarray(dataStart, dataStart + compressedSize);

    let dexBuf;
    if (compressionMethod === 0) {
      dexBuf = rawSlice;
    } else if (compressionMethod === 8) {
      dexBuf = zlib.inflateRawSync(rawSlice);
    } else {
      throw new Error(`Unsupported ZIP compression method ${compressionMethod} for ${fileName}`);
    }
    dexFiles.push({ name: fileName, buffer: dexBuf });
  }

  return dexFiles;
}

export function parseDexRegisters(dexBuf, packagePrefix = 'Lcom/omnireader/') {
  if (dexBuf.length < 112) {
    throw new Error('DEX buffer too small');
  }
  const magic = dexBuf.subarray(0, 4).toString('ascii');
  if (magic !== 'dex\n') {
    throw new Error(`Invalid DEX magic: ${JSON.stringify(magic)}`);
  }

  const stringIdsSize = dexBuf.readUInt32LE(56);
  const stringIdsOff = dexBuf.readUInt32LE(60);
  const typeIdsSize = dexBuf.readUInt32LE(64);
  const typeIdsOff = dexBuf.readUInt32LE(68);
  const methodIdsSize = dexBuf.readUInt32LE(88);
  const methodIdsOff = dexBuf.readUInt32LE(92);
  const classDefsSize = dexBuf.readUInt32LE(96);
  const classDefsOff = dexBuf.readUInt32LE(100);

  const stringCache = new Map();
  const getString = (idx) => {
    if (idx < 0 || idx >= stringIdsSize) return `<str#${idx}>`;
    let cached = stringCache.get(idx);
    if (cached === undefined) {
      const dataOff = dexBuf.readUInt32LE(stringIdsOff + idx * 4);
      cached = readMutf8String(dexBuf, dataOff);
      stringCache.set(idx, cached);
    }
    return cached;
  };

  const getType = (typeIdx) => {
    if (typeIdx < 0 || typeIdx >= typeIdsSize) return `<type#${typeIdx}>`;
    const descriptorIdx = dexBuf.readUInt32LE(typeIdsOff + typeIdx * 4);
    return getString(descriptorIdx);
  };

  const getMethodName = (methodIdx) => {
    if (methodIdx < 0 || methodIdx >= methodIdsSize) return `<method#${methodIdx}>`;
    const off = methodIdsOff + methodIdx * 8;
    const classIdx = dexBuf.readUInt16LE(off);
    const nameIdx = dexBuf.readUInt32LE(off + 4);
    const classDesc = getType(classIdx).replace(/^L/, '').replace(/;$/, '').replace(/\//g, '.');
    return `${classDesc}.${getString(nameIdx)}`;
  };

  const results = [];
  for (let i = 0; i < classDefsSize; i += 1) {
    const defOff = classDefsOff + i * 32;
    const classIdx = dexBuf.readUInt32LE(defOff);
    const classDesc = getType(classIdx);
    if (packagePrefix && !classDesc.startsWith(packagePrefix)) {
      continue;
    }
    const classDataOff = dexBuf.readUInt32LE(defOff + 24);
    if (classDataOff === 0) {
      continue;
    }

    const state = { offset: classDataOff };
    const staticFieldsSize = readUleb128(dexBuf, state);
    const instanceFieldsSize = readUleb128(dexBuf, state);
    const directMethodsSize = readUleb128(dexBuf, state);
    const virtualMethodsSize = readUleb128(dexBuf, state);

    for (let f = 0; f < staticFieldsSize + instanceFieldsSize; f += 1) {
      readUleb128(dexBuf, state);
      readUleb128(dexBuf, state);
    }

    const readMethods = (count) => {
      let methodIdx = 0;
      for (let m = 0; m < count; m += 1) {
        methodIdx += readUleb128(dexBuf, state);
        readUleb128(dexBuf, state); // access_flags
        const codeOff = readUleb128(dexBuf, state);
        if (codeOff > 0 && codeOff + 16 <= dexBuf.length) {
          const registersSize = dexBuf.readUInt16LE(codeOff);
          const insSize = dexBuf.readUInt16LE(codeOff + 2);
          const outsSize = dexBuf.readUInt16LE(codeOff + 4);
          results.push({
            method: getMethodName(methodIdx),
            registersSize,
            insSize,
            outsSize,
          });
        }
      }
    };

    readMethods(directMethodsSize);
    readMethods(virtualMethodsSize);
  }

  return results;
}

export function inspectApkRegisters(apkPath, options = {}) {
  const pkg = options.packageName ?? 'Lcom/omnireader/';
  const packagePrefix = pkg.startsWith('L') ? pkg : `L${pkg.replace(/\./g, '/')}/`;
  const apkBuf = fs.readFileSync(apkPath);
  const dexFiles = extractDexBuffersFromApk(apkBuf);
  const allMethods = [];
  for (const dex of dexFiles) {
    const parsed = parseDexRegisters(dex.buffer, packagePrefix);
    for (const item of parsed) {
      allMethods.push({ ...item, dex: dex.name });
    }
  }
  allMethods.sort((a, b) => b.registersSize - a.registersSize);
  return {
    dexCount: dexFiles.length,
    methodCount: allMethods.length,
    maxRegisters: allMethods.length > 0 ? allMethods[0].registersSize : 0,
    topMethods: allMethods.slice(0, options.top ?? 10),
    allMethods,
  };
}

function parseCli(argv) {
  const opts = {
    apk: path.resolve('android/app/build/outputs/apk/release/app-release.apk'),
    packageName: 'com.omnireader',
    maxRegisters: 200,
    top: 10,
  };
  for (let i = 2; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--apk' && argv[i + 1]) {
      opts.apk = path.resolve(argv[++i]);
    } else if (a === '--package' && argv[i + 1]) {
      opts.packageName = argv[++i];
    } else if (a === '--max-registers' && argv[i + 1]) {
      opts.maxRegisters = Number(argv[++i]);
    } else if (a === '--top' && argv[i + 1]) {
      opts.top = Number(argv[++i]);
    }
  }
  return opts;
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url));
if (isMain) {
  const opts = parseCli(process.argv);
  if (!fs.existsSync(opts.apk)) {
    console.error(`ERROR: APK not found at ${opts.apk}`);
    process.exit(1);
  }
  const report = inspectApkRegisters(opts.apk, opts);
  console.log(`DEX register audit (${opts.apk}): dexFiles=${report.dexCount}, matchedMethods=${report.methodCount}, maxRegisters=${report.maxRegisters}, limit=<${opts.maxRegisters}`);
  report.topMethods.forEach((m, idx) => {
    console.log(`  #${idx + 1} [${m.dex}] regs=${m.registersSize} (ins=${m.insSize}, outs=${m.outsSize}) ${m.method}`);
  });
  if (report.methodCount === 0) {
    console.error(`ERROR: No methods matched package ${opts.packageName}`);
    process.exit(1);
  }
  const violations = report.allMethods.filter((m) => m.registersSize >= opts.maxRegisters);
  if (violations.length > 0) {
    console.error(`ERROR: ${violations.length} method(s) reached/exceeded registers_size >= ${opts.maxRegisters}`);
    process.exit(1);
  }
}
