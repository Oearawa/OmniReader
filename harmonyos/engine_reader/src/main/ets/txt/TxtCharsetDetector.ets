import { util } from '@kit.ArkTS';

export type TxtEncoding = 'UTF-8' | 'UTF-16LE' | 'UTF-16BE' | 'GB18030' | 'Big5';

export interface DetectedCharset {
  encoding: TxtEncoding;
  bomLength: number;
}

/**
 * Abstraction for byte decoding so pure ArkTS decoding works in offline
 * Hypium tests while runtime HarmonyOS uses `@kit.ArkTS` `util.TextDecoder`
 * for full GB18030 support.
 */
export interface TxtByteDecoder {
  decode(bytes: Uint8Array, encoding: TxtEncoding): string;
}

export function decodeUtf8Bytes(bytes: Uint8Array): string {
  let out = '';
  let i = 0;
  const len = bytes.length;
  while (i < len) {
    const b0 = bytes[i];
    if (b0 <= 0x7f) {
      out += String.fromCharCode(b0);
      i += 1;
    } else if (b0 >= 0xc2 && b0 <= 0xdf && i + 1 < len) {
      const cp = ((b0 & 0x1f) << 6) | (bytes[i + 1] & 0x3f);
      out += String.fromCharCode(cp);
      i += 2;
    } else if (b0 >= 0xe0 && b0 <= 0xef && i + 2 < len) {
      const cp = ((b0 & 0x0f) << 12) | ((bytes[i + 1] & 0x3f) << 6) | (bytes[i + 2] & 0x3f);
      out += String.fromCharCode(cp);
      i += 3;
    } else if (b0 >= 0xf0 && b0 <= 0xf4 && i + 3 < len) {
      const cp =
        ((b0 & 0x07) << 18) |
        ((bytes[i + 1] & 0x3f) << 12) |
        ((bytes[i + 2] & 0x3f) << 6) |
        (bytes[i + 3] & 0x3f);
      const offset = cp - 0x10000;
      out += String.fromCharCode(0xd800 + (offset >> 10), 0xdc00 + (offset & 0x3ff));
      i += 4;
    } else {
      out += '\uFFFD';
      i += 1;
    }
  }
  return out;
}

export function decodeUtf16Bytes(bytes: Uint8Array, littleEndian: boolean): string {
  let out = '';
  const pairCount = Math.floor(bytes.length / 2);
  for (let i = 0; i < pairCount; i++) {
    const b0 = bytes[i * 2];
    const b1 = bytes[i * 2 + 1];
    const codeUnit = littleEndian ? (b0 | (b1 << 8)) : ((b0 << 8) | b1);
    out += String.fromCharCode(codeUnit);
  }
  return out;
}

/**
 * Pure ArkTS byte decoder for UTF-8 and UTF-16LE/BE (safe in offline Local Unit Tests).
 */
export class PureArkTsByteDecoder implements TxtByteDecoder {
  decode(bytes: Uint8Array, encoding: TxtEncoding): string {
    if (encoding === 'UTF-16LE') {
      return decodeUtf16Bytes(bytes, true);
    }
    if (encoding === 'UTF-16BE') {
      return decodeUtf16Bytes(bytes, false);
    }
    return decodeUtf8Bytes(bytes);
  }
}

/**
 * HarmonyOS runtime decoder delegating GB18030 (and optionally UTF-8/UTF-16)
 * to `@kit.ArkTS` `util.TextDecoder`, with pure ArkTS fallback if unavailable in mock VM.
 */
export class HarmonyTxtByteDecoder implements TxtByteDecoder {
  private readonly fallback: PureArkTsByteDecoder = new PureArkTsByteDecoder();

  decode(bytes: Uint8Array, encoding: TxtEncoding): string {
    if (encoding === 'GB18030' || encoding === 'Big5') {
      try {
        const charsetLabel = encoding === 'Big5' ? 'big5' : 'gb18030';
        const decoder = util.TextDecoder.create(charsetLabel, { ignoreBOM: true });
        return decoder.decodeToString(bytes, { stream: false });
      } catch (err) {
        return this.fallback.decode(bytes, 'UTF-8');
      }
    }
    return this.fallback.decode(bytes, encoding);
  }
}

/**
 * Strict UTF-8 validation that tolerates a truncated trailing multi-byte sequence
 * at the end of a fixed-size sample buffer.
 */
export function isValidUtf8Sample(bytes: Uint8Array, allowLeadingContinuation: boolean = false): boolean {
  let i = 0;
  const len = bytes.length;
  if (allowLeadingContinuation) {
    let skipped = 0;
    while (i < len && skipped < 3 && (bytes[i] & 0xc0) === 0x80) {
      i += 1;
      skipped += 1;
    }
  }
  while (i < len) {
    const b0 = bytes[i];
    if (b0 <= 0x7f) {
      i += 1;
      continue;
    }
    let expectedContinuation = 0;
    if (b0 >= 0xc2 && b0 <= 0xdf) {
      expectedContinuation = 1;
    } else if (b0 >= 0xe0 && b0 <= 0xef) {
      expectedContinuation = 2;
    } else if (b0 >= 0xf0 && b0 <= 0xf4) {
      expectedContinuation = 3;
    } else {
      return false;
    }

    if (i + expectedContinuation >= len) {
      for (let k = 1; k < len - i; k++) {
        if ((bytes[i + k] & 0xc0) !== 0x80) {
          return false;
        }
      }
      return true;
    }

    for (let k = 1; k <= expectedContinuation; k++) {
      if ((bytes[i + k] & 0xc0) !== 0x80) {
        return false;
      }
    }
    const b1 = bytes[i + 1];
    if (b0 === 0xe0 && b1 < 0xa0) {
      return false;
    }
    if (b0 === 0xed && b1 >= 0xa0) {
      return false;
    }
    if (b0 === 0xf0 && b1 < 0x90) {
      return false;
    }
    if (b0 === 0xf4 && b1 >= 0x90) {
      return false;
    }
    i += 1 + expectedContinuation;
  }
  return true;
}

/**
 * Deterministic TXT charset detector aligned with Android `TxtCharsetDetector.kt`:
 * supports UTF-8 (with/without BOM), UTF-16LE, UTF-16BE, and GB18030.
 */
export function detectTxtCharset(sample: Uint8Array): DetectedCharset {
  if (sample.length >= 3 && sample[0] === 0xef && sample[1] === 0xbb && sample[2] === 0xbf) {
    return { encoding: 'UTF-8', bomLength: 3 };
  }
  if (sample.length >= 2 && sample[0] === 0xff && sample[1] === 0xfe) {
    return { encoding: 'UTF-16LE', bomLength: 2 };
  }
  if (sample.length >= 2 && sample[0] === 0xfe && sample[1] === 0xff) {
    return { encoding: 'UTF-16BE', bomLength: 2 };
  }
  if (sample.length === 0) {
    return { encoding: 'UTF-8', bomLength: 0 };
  }
  if (isValidUtf8Sample(sample)) {
    return { encoding: 'UTF-8', bomLength: 0 };
  }
  return { encoding: 'GB18030', bomLength: 0 };
}

export function isPureAsciiSample(bytes: Uint8Array): boolean {
  for (let i = 0; i < bytes.length; i++) {
    if ((bytes[i] & 0x80) !== 0) {
      return false;
    }
  }
  return true;
}

export function detectTxtCharsetWithMidSample(headSample: Uint8Array, midSample?: Uint8Array): DetectedCharset {
  const headDetected = detectTxtCharset(headSample);
  if (headDetected.bomLength > 0) {
    return headDetected;
  }
  if (midSample !== undefined && midSample.length > 0 && isPureAsciiSample(headSample)) {
    return isValidUtf8Sample(midSample, true)
      ? { encoding: 'UTF-8', bomLength: 0 }
      : { encoding: 'GB18030', bomLength: 0 };
  }
  return headDetected;
}

export function resolveTxtEncodingByName(name?: string | null): TxtEncoding | null {
  if (name === undefined || name === null) {
    return null;
  }
  const norm = name.trim().toUpperCase();
  if (norm.length === 0 || norm === 'AUTO') {
    return null;
  }
  if (norm === 'UTF-8' || norm === 'UTF8') {
    return 'UTF-8';
  }
  if (norm === 'GB18030' || norm === 'GBK' || norm === 'GB2312') {
    return 'GB18030';
  }
  if (norm === 'BIG5' || norm === 'BIG-5') {
    return 'Big5';
  }
  if (norm === 'UTF-16LE' || norm === 'UTF16LE') {
    return 'UTF-16LE';
  }
  if (norm === 'UTF-16BE' || norm === 'UTF16BE') {
    return 'UTF-16BE';
  }
  return null;
}
