import fs from 'node:fs';
import path from 'node:path';
import { REPO_ROOT } from './cli_tools.mjs';

export function createSmokeRunDir(suiteName) {
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const dir = path.join(REPO_ROOT, '.tmp', 'smoke', `${stamp}_${suiteName}`);
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

export class SmokeRunner {
  constructor(suiteName, runDir) {
    this.suiteName = suiteName;
    this.runDir = runDir;
    this.records = [];
  }

  assert(condition, message) {
    if (!condition) {
      throw new Error(`Assertion failed: ${message}`);
    }
  }

  async step(title, fn) {
    const start = Date.now();
    console.log(`\n[STEP] ${title}`);
    try {
      const detail = await fn();
      const durationMs = Date.now() - start;
      const note = typeof detail === 'string' ? detail : '';
      this.records.push({ title, status: 'PASS', durationMs, note });
      console.log(`[PASS] ${title} (${durationMs}ms)${note ? ` -> ${note}` : ''}`);
      return detail;
    } catch (err) {
      const durationMs = Date.now() - start;
      const note = err instanceof Error ? err.message : String(err);
      this.records.push({ title, status: 'FAIL', durationMs, note });
      console.error(`[FAIL] ${title} (${durationMs}ms): ${note}`);
      throw err;
    }
  }

  printSummary() {
    const passed = this.records.filter((r) => r.status === 'PASS').length;
    const failed = this.records.filter((r) => r.status === 'FAIL').length;
    console.log(`\n==================== SMOKE SUMMARY (${this.suiteName}) ====================`);
    console.log(`Artifacts: ${this.runDir}`);
    for (const r of this.records) {
      const dur = `${r.durationMs}ms`.padStart(7);
      const note = r.note ? ` | ${r.note}` : '';
      console.log(`  [${r.status}] ${dur}  ${r.title}${note}`);
    }
    console.log(`Total: ${this.records.length}, Passed: ${passed}, Failed: ${failed}`);
    console.log('====================================================================\n');
    return failed === 0;
  }
}
