import fs from 'fs';
import path from 'path';
import { harTasks } from '@ohos/hvigor-ohos-plugin';

function syncSharedTestVectors(): void {
  const vectorsDir = path.resolve(__dirname, '../../shared/test-vectors');
  const outFile = path.resolve(__dirname, 'src/test/SharedVectorsData.generated.ets');
  if (!fs.existsSync(vectorsDir)) {
    throw new Error(`Shared test vectors directory not found: ${vectorsDir}`);
  }
  const readRaw = (name: string): string =>
    fs.readFileSync(path.join(vectorsDir, name), 'utf8');

  const content = [
    '// AUTO-GENERATED from ../../shared/test-vectors/*.json by core_model/hvigorfile.ts. Do not edit.',
    `export const PARTIAL_HASH_VECTORS_JSON: string = ${JSON.stringify(readRaw('partial_hash.vectors.json'))};`,
    `export const SYNC_CONFLICT_VECTORS_JSON: string = ${JSON.stringify(readRaw('sync_conflict.vectors.json'))};`,
    `export const TXT_ANCHOR_VECTORS_JSON: string = ${JSON.stringify(readRaw('txt_anchor_fallback.vectors.json'))};`,
    `export const CONTRACT_SAMPLES_JSON: string = ${JSON.stringify(readRaw('contract_samples.vectors.json'))};`,
    `export const READER_SETTINGS_VECTORS_JSON: string = ${JSON.stringify(readRaw('reader_settings.vectors.json'))};`,
    `export const CACHE_LRU_VECTORS_JSON: string = ${JSON.stringify(readRaw('cache_lru.vectors.json'))};`,
    `export const READER_INTERACTION_VECTORS_JSON: string = ${JSON.stringify(readRaw('reader_interaction.vectors.json'))};`,
    `export const SCREEN_LAYOUT_VECTORS_JSON: string = ${JSON.stringify(readRaw('screen_layout.vectors.json'))};`,
    '',
  ].join('\n');

  fs.mkdirSync(path.dirname(outFile), { recursive: true });
  if (!fs.existsSync(outFile) || fs.readFileSync(outFile, 'utf8') !== content) {
    fs.writeFileSync(outFile, content, 'utf8');
  }
}

syncSharedTestVectors();

export default {
  system: harTasks,
  plugins: []
}
