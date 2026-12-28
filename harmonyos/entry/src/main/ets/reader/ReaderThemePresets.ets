import { CustomThemeRecord } from 'core_model';

const BUILT_IN_PRESET_PREFIX: string = 'preset_';

export const BUILT_IN_EDITORIAL_PRESET_THEMES: CustomThemeRecord[] = [
  {
    themeId: 'preset_mist_blue',
    name: '烟雨青',
    backgroundHex: '#E6EEF6',
    textHex: '#1E2B3A',
    secondaryTextHex: '#5B6D82',
    accentHex: '#2E6DA4',
    isDark: false,
    createdAt: 1,
    updatedAt: 1,
    deleted: false,
  },
  {
    themeId: 'preset_blossom',
    name: '樱雾粉',
    backgroundHex: '#F8ECEE',
    textHex: '#3A2529',
    secondaryTextHex: '#84636A',
    accentHex: '#B84B66',
    isDark: false,
    createdAt: 1,
    updatedAt: 1,
    deleted: false,
  },
  {
    themeId: 'preset_eink',
    name: '墨水屏',
    backgroundHex: '#E5E5E0',
    textHex: '#1C1C1A',
    secondaryTextHex: '#5E5E58',
    accentHex: '#3A3A36',
    isDark: false,
    createdAt: 1,
    updatedAt: 1,
    deleted: false,
  },
  {
    themeId: 'preset_nord_night',
    name: '星夜蓝',
    backgroundHex: '#1B2433',
    textHex: '#D4DCE8',
    secondaryTextHex: '#8494AB',
    accentHex: '#6FA3E8',
    isDark: true,
    createdAt: 1,
    updatedAt: 1,
    deleted: false,
  },
];

export function isBuiltInPresetThemeId(themeId: string): boolean {
  return themeId.startsWith(BUILT_IN_PRESET_PREFIX);
}

export function mergeBuiltInAndUserCustomThemes(userThemes: CustomThemeRecord[]): CustomThemeRecord[] {
  const merged: CustomThemeRecord[] = BUILT_IN_EDITORIAL_PRESET_THEMES.slice();
  for (let i = 0; i < userThemes.length; i++) {
    const item = userThemes[i];
    if (!item.deleted && !isBuiltInPresetThemeId(item.themeId)) {
      merged.push(item);
    }
  }
  return merged;
}
