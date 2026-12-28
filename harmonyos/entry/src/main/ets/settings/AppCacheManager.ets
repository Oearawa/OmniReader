import { fileIo } from '@kit.CoreFileKit';
import { isProtectedFromCacheClear } from 'core_model';

export function formatCacheBytes(bytes: number): string {
  const safe = bytes < 0 ? 0 : bytes;
  if (safe < 1024) {
    return `${Math.floor(safe)} B`;
  }
  if (safe < 1024 * 1024) {
    return `${(safe / 1024).toFixed(1)} KB`;
  }
  if (safe < 1024 * 1024 * 1024) {
    return `${(safe / (1024 * 1024)).toFixed(1)} MB`;
  }
  return `${(safe / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

function computeDirSizeSync(dirPath: string): number {
  if (dirPath.length === 0) {
    return 0;
  }
  try {
    if (!fileIo.accessSync(dirPath)) {
      return 0;
    }
    const st = fileIo.statSync(dirPath);
    if (!st.isDirectory()) {
      return st.size > 0 ? st.size : 0;
    }
    const entries = fileIo.listFileSync(dirPath);
    let total = 0;
    for (let i = 0; i < entries.length; i++) {
      const childPath = `${dirPath}/${entries[i]}`;
      total += computeDirSizeSync(childPath);
    }
    return total;
  } catch {
    return 0;
  }
}

function removeEntryRecursiveSync(targetPath: string): void {
  try {
    const st = fileIo.statSync(targetPath);
    if (st.isDirectory()) {
      const children = fileIo.listFileSync(targetPath);
      for (let i = 0; i < children.length; i++) {
        removeEntryRecursiveSync(`${targetPath}/${children[i]}`);
      }
      fileIo.rmdirSync(targetPath);
    } else {
      fileIo.unlinkSync(targetPath);
    }
  } catch {
    // Ignore locked or already deleted entries
  }
}

function clearDirChildrenSync(dirPath: string, relativeRoot: string): void {
  if (dirPath.length === 0) {
    return;
  }
  try {
    if (!fileIo.accessSync(dirPath)) {
      return;
    }
    const entries = fileIo.listFileSync(dirPath);
    for (let i = 0; i < entries.length; i++) {
      const rel = `${relativeRoot}/${entries[i]}`;
      if (isProtectedFromCacheClear(rel)) {
        continue;
      }
      removeEntryRecursiveSync(`${dirPath}/${entries[i]}`);
    }
  } catch {
    // Ignore inaccessible cache directory
  }
}

export function computeAppCacheSizeBytes(cacheDir: string, filesDir: string): number {
  let total = 0;
  if (cacheDir.length > 0) {
    total += computeDirSizeSync(cacheDir);
  }
  if (filesDir.length > 0) {
    total += computeDirSizeSync(`${filesDir}/online_cache`);
  }
  return total;
}

export function clearAppCacheBytes(cacheDir: string, filesDir: string): number {
  const before = computeAppCacheSizeBytes(cacheDir, filesDir);
  if (cacheDir.length > 0 && !isProtectedFromCacheClear('cache')) {
    clearDirChildrenSync(cacheDir, 'cache');
  }
  if (filesDir.length > 0 && !isProtectedFromCacheClear('online_cache')) {
    clearDirChildrenSync(`${filesDir}/online_cache`, 'online_cache');
  }
  const after = computeAppCacheSizeBytes(cacheDir, filesDir);
  return Math.max(0, before - after);
}
