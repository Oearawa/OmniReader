import { sha256Hex } from './Sha256';

export const PARTIAL_HASH_CHUNK_SIZE: number = 65536;

export function generateLcgBytes(length: number, seed: number): Uint8Array {
  const buf = new Uint8Array(length);
  for (let i = 0; i < length; i++) {
    buf[i] = (seed + i * 31 + Math.floor(i / 256) * 17) & 0xff;
  }
  return buf;
}

/**
 * Computes OmniReader deterministic partial SHA-256 hash (`omni_reader_partial_sha256_v1`)
 * from pre-sliced head/mid/tail buffers without reading the entire file into memory.
 */
export function computePartialHashFromSlices(
  head: Uint8Array,
  mid: Uint8Array,
  tail: Uint8Array,
  fileSize: number,
): string {
  const headLen = head.length;
  const midLen = mid.length;
  const tailLen = tail.length;
  const combined = new Uint8Array(headLen + midLen + tailLen + 8);
  combined.set(head, 0);
  combined.set(mid, headLen);
  combined.set(tail, headLen + midLen);

  const view = new DataView(combined.buffer);
  const sizeHi = Math.floor(fileSize / 0x100000000);
  const sizeLo = fileSize >>> 0;
  view.setUint32(headLen + midLen + tailLen, sizeHi, false);
  view.setUint32(headLen + midLen + tailLen + 4, sizeLo, false);

  return sha256Hex(combined);
}

/**
 * OmniReader deterministic partial SHA-256 hash (`omni_reader_partial_sha256_v1`).
 * Matches `shared/scripts/algorithms.mjs` and Android `PartialHash.kt` byte-for-byte.
 */
export function computePartialHash(bytes: Uint8Array): string {
  const fileSize = bytes.length;
  const chunkSize = PARTIAL_HASH_CHUNK_SIZE;

  const headLen = Math.min(chunkSize, fileSize);
  const head = bytes.subarray(0, headLen);

  const midOffset = Math.floor(Math.max(0, fileSize - chunkSize) / 2);
  const midLen = Math.min(chunkSize, fileSize - midOffset);
  const mid = bytes.subarray(midOffset, midOffset + midLen);

  const tailOffset = Math.max(0, fileSize - chunkSize);
  const tailLen = Math.min(chunkSize, fileSize - tailOffset);
  const tail = bytes.subarray(tailOffset, tailOffset + tailLen);

  return computePartialHashFromSlices(head, mid, tail, fileSize);
}
