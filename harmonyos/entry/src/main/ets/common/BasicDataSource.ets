/**
 * Lightweight generic ArkUI LazyForEach DataSource.
 * Supports full reloads and O(1) incremental tail/head mutations (`onDataAdd` / `onDataDelete`)
 * so continuous chapter scrolling avoids `onDataReloaded()` viewport destruction.
 */
export class BasicDataSource<T> implements IDataSource {
  private items: T[] = [];
  private fingerprints: string[] = [];
  private listeners: DataChangeListener[] = [];

  reload(nextItems: T[]): void {
    this.items = nextItems.slice();
    this.fingerprints = [];
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  /**
   * Incremental fingerprint-based list sync that avoids full `onDataReloaded()` rebuilds.
   * Tracks previous item fingerprints internally so external UI state changes (e.g. selection or
   * unread badges) accurately trigger `onDataChange(i)` ONLY for the affected rows.
   * - Common prefix with matching keys: dispatches `onDataChange(i)` only where fingerprint changed.
   * - Tail append / tail delete: dispatches `onDataAdd` / `onDataDelete`.
   * - Middle insert, reorder, or duplicate keys: safely falls back to `reload()` to prevent stale node reuse.
   */
  setDataStable(
    nextItems: T[],
    getKey: (item: T) => string,
    getFingerprint: (item: T) => string,
  ): void {
    const oldLen: number = this.items.length;
    const nextLen: number = nextItems.length;
    if (oldLen === 0 && nextLen === 0) {
      return;
    }

    const nextFingerprints: string[] = [];
    const seenKeys: Set<string> = new Set<string>();
    for (let i = 0; i < nextLen; i++) {
      const k: string = getKey(nextItems[i]);
      if (seenKeys.has(k)) {
        this.items = nextItems.slice();
        this.fingerprints = [];
        for (let l = 0; l < this.listeners.length; l++) {
          this.listeners[l].onDataReloaded();
        }
        return;
      }
      seenKeys.add(k);
      nextFingerprints.push(getFingerprint(nextItems[i]));
    }

    const hasStoredFingerprints: boolean = this.fingerprints.length === oldLen;
    const commonLen: number = Math.min(oldLen, nextLen);
    const changedIndices: number[] = [];
    for (let i = 0; i < commonLen; i++) {
      if (getKey(this.items[i]) !== getKey(nextItems[i])) {
        this.items = nextItems.slice();
        this.fingerprints = nextFingerprints;
        for (let l = 0; l < this.listeners.length; l++) {
          this.listeners[l].onDataReloaded();
        }
        return;
      }
      const prevFp: string = hasStoredFingerprints
        ? this.fingerprints[i]
        : getFingerprint(this.items[i]);
      if (prevFp !== nextFingerprints[i]) {
        changedIndices.push(i);
      }
    }

    this.items = nextItems.slice();
    this.fingerprints = nextFingerprints;

    for (let i = 0; i < changedIndices.length; i++) {
      const changedIdx: number = changedIndices[i];
      for (let l = 0; l < this.listeners.length; l++) {
        this.listeners[l].onDataChange(changedIdx);
      }
    }

    if (nextLen > oldLen) {
      for (let i = oldLen; i < nextLen; i++) {
        for (let l = 0; l < this.listeners.length; l++) {
          this.listeners[l].onDataAdd(i);
        }
      }
    } else if (nextLen < oldLen) {
      for (let i = oldLen - 1; i >= nextLen; i--) {
        for (let l = 0; l < this.listeners.length; l++) {
          this.listeners[l].onDataDelete(i);
        }
      }
    }
  }

  appendItems(newItems: T[]): number {
    if (newItems.length === 0) {
      return 0;
    }
    this.fingerprints = [];
    const startIndex = this.items.length;
    for (let i = 0; i < newItems.length; i++) {
      this.items.push(newItems[i]);
    }
    for (let i = 0; i < newItems.length; i++) {
      const addedIdx = startIndex + i;
      for (let l = 0; l < this.listeners.length; l++) {
        this.listeners[l].onDataAdd(addedIdx);
      }
    }
    return newItems.length;
  }

  prependItems(newItems: T[]): number {
    if (newItems.length === 0) {
      return 0;
    }
    this.fingerprints = [];
    const merged: T[] = [];
    for (let i = 0; i < newItems.length; i++) {
      merged.push(newItems[i]);
    }
    for (let i = 0; i < this.items.length; i++) {
      merged.push(this.items[i]);
    }
    this.items = merged;
    for (let i = 0; i < newItems.length; i++) {
      for (let l = 0; l < this.listeners.length; l++) {
        this.listeners[l].onDataAdd(i);
      }
    }
    return newItems.length;
  }

  trimHead(count: number): number {
    const actual = Math.max(0, Math.min(Math.floor(count), this.items.length));
    if (actual === 0) {
      return 0;
    }
    this.fingerprints = [];
    this.items.splice(0, actual);
    for (let i = 0; i < actual; i++) {
      for (let l = 0; l < this.listeners.length; l++) {
        this.listeners[l].onDataDelete(0);
      }
    }
    return actual;
  }

  trimTail(count: number): number {
    const actual = Math.max(0, Math.min(Math.floor(count), this.items.length));
    if (actual === 0) {
      return 0;
    }
    this.fingerprints = [];
    const startIndex = this.items.length - actual;
    this.items.splice(startIndex, actual);
    for (let i = actual - 1; i >= 0; i--) {
      const delIdx = startIndex + i;
      for (let l = 0; l < this.listeners.length; l++) {
        this.listeners[l].onDataDelete(delIdx);
      }
    }
    return actual;
  }

  getAllItems(): T[] {
    return this.items;
  }

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    const safeIdx = Math.max(0, Math.min(this.items.length - 1, index));
    return this.items[safeIdx];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (!this.listeners.includes(listener)) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  getListenerCount(): number {
    return this.listeners.length;
  }
}
