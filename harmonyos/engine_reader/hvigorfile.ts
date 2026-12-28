import fs from 'fs';
import path from 'path';
import { harTasks } from '@ohos/hvigor-ohos-plugin';

function syncSharedTestVectors(): void {
  const sharedDir = path.resolve(__dirname, '../../shared');
  const rulesPath = path.join(sharedDir, 'contracts/txt_chapter_rules.json');
  const txtVectorsPath = path.join(sharedDir, 'test-vectors/txt_chapter_split.vectors.json');
  const epubVectorsPath = path.join(sharedDir, 'test-vectors/epub_cfi.vectors.json');

  const txtOut = path.resolve(__dirname, 'src/test/TxtChapterVectors.generated.ets');
  const epubOut = path.resolve(__dirname, 'src/test/EpubCfiVectors.generated.ets');

  const txtContent = [
    '// AUTO-GENERATED from ../../shared/contracts/txt_chapter_rules.json and test-vectors/txt_chapter_split.vectors.json.',
    `export const TXT_CHAPTER_RULES_JSON: string = ${JSON.stringify(fs.readFileSync(rulesPath, 'utf8'))};`,
    `export const TXT_CHAPTER_SPLIT_VECTORS_JSON: string = ${JSON.stringify(fs.readFileSync(txtVectorsPath, 'utf8'))};`,
    '',
  ].join('\n');

  const epubContent = [
    '// AUTO-GENERATED from ../../shared/test-vectors/epub_cfi.vectors.json.',
    `export const EPUB_CFI_VECTORS_JSON: string = ${JSON.stringify(fs.readFileSync(epubVectorsPath, 'utf8'))};`,
    '',
  ].join('\n');

  fs.mkdirSync(path.dirname(txtOut), { recursive: true });
  if (!fs.existsSync(txtOut) || fs.readFileSync(txtOut, 'utf8') !== txtContent) {
    fs.writeFileSync(txtOut, txtContent, 'utf8');
  }
  if (!fs.existsSync(epubOut) || fs.readFileSync(epubOut, 'utf8') !== epubContent) {
    fs.writeFileSync(epubOut, epubContent, 'utf8');
  }
}

syncSharedTestVectors();

export default {
  system: harTasks,
  plugins: []
}
