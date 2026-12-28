import multiDimensionalWebDavSyncTest from './MultiDimensionalWebDavSync.test';
import webDavSyncTest from './WebDavSync.test';

export default function testsuite(): void {
  webDavSyncTest();
  multiDimensionalWebDavSyncTest();
}
