import { asset } from '@kit.AssetStoreKit';
import { utf8Encode } from 'core_model';
import { WebDavConfig, decodeUtf8BytesSafe } from './WebDavSyncContract';

export interface SyncCredentialStore {
  save(config: WebDavConfig): Promise<void>;
  load(): Promise<WebDavConfig | null>;
  clear(): Promise<void>;
}

export class InMemoryCredentialStore implements SyncCredentialStore {
  private stored: WebDavConfig | null;

  constructor(initial: WebDavConfig | null = null) {
    this.stored = initial;
  }

  async save(config: WebDavConfig): Promise<void> {
    this.stored = config;
  }

  async load(): Promise<WebDavConfig | null> {
    return this.stored;
  }

  async clear(): Promise<void> {
    this.stored = null;
  }
}

const ASSET_ALIAS: string = 'omnireader_webdav_config_v1';

/**
 * Persists WebDAV credentials securely in HarmonyOS `@kit.AssetStoreKit`
 * (TEE/HUKS backed, never stored as plaintext).
 */
export class HarmonyAssetCredentialStore implements SyncCredentialStore {
  private readonly aliasBytes: Uint8Array = utf8Encode(ASSET_ALIAS);

  async save(config: WebDavConfig): Promise<void> {
    const secretBytes = utf8Encode(JSON.stringify(config));
    const attr: asset.AssetMap = new Map();
    attr.set(asset.Tag.ALIAS, this.aliasBytes);
    attr.set(asset.Tag.SECRET, secretBytes);
    attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    await asset.add(attr);
  }

  async load(): Promise<WebDavConfig | null> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.aliasBytes);
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const results: Array<asset.AssetMap> = await asset.query(query);
      if (results.length === 0) {
        return null;
      }
      const secretVal = results[0].get(asset.Tag.SECRET);
      if (secretVal instanceof Uint8Array) {
        return JSON.parse(decodeUtf8BytesSafe(secretVal)) as WebDavConfig;
      }
      return null;
    } catch (err) {
      return null;
    }
  }

  async clear(): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.aliasBytes);
    try {
      await asset.remove(query);
    } catch (err) {
      // Ignore not-found on clear
    }
  }
}
