import { describe, it, expect } from '@ohos/hypium';
import {
  InMemoryPersistenceStore,
  OpdsCatalogConfig,
  classifyOpdsLink,
  expandOpdsSearchTemplate,
  resolveOpdsUrl,
  sanitizeTransferFilename,
} from '../../Index';

export default function opdsAndLanModelsTest(): void {
  describe('OpdsAndLanModelsTest', () => {
    it('sanitizes_filenames_and_blocks_traversal_and_invalid_ext', 0, () => {
      const okCn = sanitizeTransferFilename('  龙族1：火之晨曦.epub  ');
      expect(okCn.valid).assertTrue();
      expect(okCn.safeName).assertEqual('龙族1：火之晨曦.epub');
      expect(okCn.extension).assertEqual('epub');
      expect(okCn.format).assertEqual('EPUB');

      const winFake = sanitizeTransferFilename('C:\\fakepath\\三体全集.TXT');
      expect(winFake.valid).assertTrue();
      expect(winFake.safeName).assertEqual('三体全集.txt');
      expect(winFake.format).assertEqual('TXT');

      const ctrlStrip = sanitizeTransferFilename('books/深入理解\u0000计算机系统.PDF');
      expect(ctrlStrip.valid).assertTrue();
      expect(ctrlStrip.safeName).assertEqual('深入理解计算机系统.pdf');
      expect(ctrlStrip.format).assertEqual('PDF');

      expect(sanitizeTransferFilename('../../etc/passwd.epub').valid).assertFalse();
      expect(sanitizeTransferFilename('..\\..\\secret.txt').valid).assertFalse();
      expect(sanitizeTransferFilename('books/../evil.pdf').valid).assertFalse();
      expect(sanitizeTransferFilename('payload.exe').valid).assertFalse();
      expect(sanitizeTransferFilename('.epub').valid).assertFalse();
    });

    it('resolves_opds_urls_and_expands_search_templates', 0, () => {
      expect(resolveOpdsUrl('http://198.51.100.10:8083/opds/new', 'https://cdn.example.com/1.jpg'))
        .assertEqual('https://cdn.example.com/1.jpg');
      expect(resolveOpdsUrl('https://lib.example.com/opds/', '//img.example.com/c.png'))
        .assertEqual('https://img.example.com/c.png');
      expect(resolveOpdsUrl('http://198.51.100.10:8083/opds/books/page2', '/opds/download/42/epub'))
        .assertEqual('http://198.51.100.10:8083/opds/download/42/epub');
      expect(resolveOpdsUrl('http://198.51.100.10:8083/opds/sub/feed.xml', '../download/book.pdf'))
        .assertEqual('http://198.51.100.10:8083/opds/download/book.pdf');

      expect(expandOpdsSearchTemplate('http://198.51.100.10:8083/opds/search/{searchTerms}', '三体 刘慈欣'))
        .assertEqual('http://198.51.100.10:8083/opds/search/%E4%B8%89%E4%BD%93%20%E5%88%98%E6%85%88%E6%AC%A3');
      expect(expandOpdsSearchTemplate('https://komga.local/opds/v1.2/catalog?search={searchTerms}&page={startPage?}', 'Dune & Co'))
        .assertEqual('https://komga.local/opds/v1.2/catalog?search=Dune%20%26%20Co');
      expect(expandOpdsSearchTemplate('http://127.0.0.1:8080/opds/search', 'test'))
        .assertEqual('http://127.0.0.1:8080/opds/search?q=test');
    });

    it('classifies_opds_links_accurately', 0, () => {
      expect(classifyOpdsLink('subsection', 'application/atom+xml;profile=opds-catalog;kind=navigation', '/opds/new').kind)
        .assertEqual('navigation');
      const acqEpub = classifyOpdsLink('http://opds-spec.org/acquisition/open-access', 'application/epub+zip', '/dl/1');
      expect(acqEpub.kind).assertEqual('acquisition');
      expect(acqEpub.format).assertEqual('epub');
      const acqPdf = classifyOpdsLink('http://opds-spec.org/acquisition', 'application/octet-stream', '/files/csapp.pdf?dl=1');
      expect(acqPdf.kind).assertEqual('acquisition');
      expect(acqPdf.format).assertEqual('pdf');
      expect(classifyOpdsLink('http://opds-spec.org/image/thumbnail', 'image/jpeg', '/c/1.jpg').kind)
        .assertEqual('image');
      expect(classifyOpdsLink('next', 'application/atom+xml', '/opds/new?offset=20').kind)
        .assertEqual('next');
      expect(classifyOpdsLink('search', 'application/opensearchdescription+xml', '/opds/search.xml').kind)
        .assertEqual('search');
    });

    it('supports_in_memory_opds_catalog_dao_crud', 0, async () => {
      const store = new InMemoryPersistenceStore();
      const c1: OpdsCatalogConfig = {
        catalogId: 'cat-1',
        name: 'Calibre',
        baseUrl: 'http://198.51.100.2:8083/opds',
        username: 'u1',
        password: 'p1',
        createdAt: 100,
        updatedAt: 100,
      };
      const c2: OpdsCatalogConfig = {
        catalogId: 'cat-2',
        name: 'Komga',
        baseUrl: 'https://komga.local/opds',
        createdAt: 200,
        updatedAt: 300,
      };
      await store.opdsCatalogs.upsert(c1);
      await store.opdsCatalogs.upsert(c2);
      const list1 = await store.opdsCatalogs.listAll();
      expect(list1.length).assertEqual(2);
      expect(list1[0].catalogId).assertEqual('cat-2');

      await store.opdsCatalogs.deleteById('cat-2');
      const deleted = await store.opdsCatalogs.getById('cat-2');
      expect(deleted === null).assertTrue();
    });
  });
}
