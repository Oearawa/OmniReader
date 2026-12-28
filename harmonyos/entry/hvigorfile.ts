import fs from 'fs';
import path from 'path';
import { hapTasks } from '@ohos/hvigor-ohos-plugin';

function copyDirectoryRecursive(srcDir: string, destDir: string): void {
  fs.mkdirSync(destDir, { recursive: true });
  const entries = fs.readdirSync(srcDir, { withFileTypes: true });
  for (const entry of entries) {
    const srcPath = path.join(srcDir, entry.name);
    const destPath = path.join(destDir, entry.name);
    if (entry.isDirectory()) {
      copyDirectoryRecursive(srcPath, destPath);
    } else if (entry.isFile()) {
      const content = fs.readFileSync(srcPath);
      if (!fs.existsSync(destPath) || !fs.readFileSync(destPath).equals(content)) {
        fs.writeFileSync(destPath, content);
      }
    }
  }
}

function syncSharedEpubRuntime(): void {
  const srcDist = path.resolve(__dirname, '../../shared/epub-runtime/dist');
  const outDir = path.resolve(__dirname, 'src/main/resources/rawfile/epub');
  if (!fs.existsSync(path.join(srcDist, 'reader.html'))) {
    throw new Error(`Shared EPUB foliate-js dist not found: ${srcDist}. Run shared build first.`);
  }
  copyDirectoryRecursive(srcDist, outDir);
}

syncSharedEpubRuntime();

export default {
  system: hapTasks,
  plugins: []
}
