export {
  WebDavConfig,
  WebDavHttpRequest,
  WebDavHttpResponse,
  WebDavProbeResult,
  WebDavTransport,
  WebDavClient,
  WEBDAV_DIRECTORY_SEGMENTS,
  WEBDAV_ANNOTATIONS_DIRECTORY_SEGMENTS,
  WEBDAV_SETTINGS_DIRECTORY_SEGMENTS,
  WEBDAV_STATS_DIRECTORY_SEGMENTS,
  WEBDAV_BOOKSHELF_DIRECTORY_SEGMENTS,
  WEBDAV_RULES_DIRECTORY_SEGMENTS,
  WEBDAV_PROGRESS_PREFIX,
  WEBDAV_ANNOTATIONS_PREFIX,
  WEBDAV_SETTINGS_RELATIVE_PATH,
  WEBDAV_STATS_RELATIVE_PATH,
  WEBDAV_BOOK_GROUPS_RELATIVE_PATH,
  WEBDAV_REPLACE_RULES_RELATIVE_PATH,
  WEBDAV_FILE_EXTENSION,
  WEBDAV_CONTENT_TYPE_JSON,
  encodeBase64,
  decodeUtf8BytesSafe,
  encodeBasicAuthHeader,
  sanitizeBookIdForWebDav,
  buildWebDavProgressPath,
  buildWebDavAnnotationsPath,
  buildWebDavUrl,
} from './src/main/ets/WebDavSyncContract';

export {
  HarmonyHttpWebDavTransport,
  StandardWebDavClient,
  isSameWebDavOrigin,
  resolveRedirectLocation,
  parsePropfindHrefs,
  parsePropfindCollections,
} from './src/main/ets/StandardWebDavClient';

export {
  SyncCredentialStore,
  InMemoryCredentialStore,
  HarmonyAssetCredentialStore,
} from './src/main/ets/SyncCredentialStore';

export {
  SyncOutcomeType,
  SyncOutcome,
  BookAnnotationsSyncPayload,
  ReadingStatsSyncPayload,
  AnnotationsSyncResult,
  SettingsSyncResult,
  StatsSyncResult,
  FullSyncSummary,
  formatFullSyncSummaryText,
  secondsToRoundedMinutes,
  SyncCoordinator,
  DebouncedSyncUploader,
} from './src/main/ets/SyncCoordinator';
