import { relationalStore } from '@kit.ArkData';
import { CustomThemeDao, CustomThemeRecord, OpdsCatalogConfig, OpdsCatalogDao, ReplaceRuleDao, ReplaceRuleRecord } from 'core_model';
import { RdbHolder } from './HarmonyRdbHolder';

export class ArkDataOpdsCatalogDao implements OpdsCatalogDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  async listAll(): Promise<OpdsCatalogConfig[]> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('opds_catalogs');
    preds.orderByDesc('updated_at');
    const rs = await db.query(preds);
    const out: OpdsCatalogConfig[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push(this.readRow(rs));
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async getById(catalogId: string): Promise<OpdsCatalogConfig | null> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('opds_catalogs');
    preds.equalTo('catalog_id', catalogId);
    const rs = await db.query(preds);
    try {
      if (rs.goToFirstRow()) {
        return this.readRow(rs);
      }
      return null;
    } finally {
      rs.close();
    }
  }

  async upsert(catalog: OpdsCatalogConfig): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      catalog_id: catalog.catalogId,
      name: catalog.name,
      base_url: catalog.baseUrl,
      username: catalog.username ?? null,
      password: catalog.password ?? null,
      created_at: catalog.createdAt,
      updated_at: catalog.updatedAt,
    };
    const preds = new relationalStore.RdbPredicates('opds_catalogs');
    preds.equalTo('catalog_id', catalog.catalogId);
    const updated = await db.update(bucket, preds);
    if (updated <= 0) {
      await db.insert('opds_catalogs', bucket);
    }
  }

  async deleteById(catalogId: string): Promise<void> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('opds_catalogs');
    preds.equalTo('catalog_id', catalogId);
    await db.delete(preds);
  }

  private readRow(rs: relationalStore.ResultSet): OpdsCatalogConfig {
    const userIdx = rs.getColumnIndex('username');
    const passIdx = rs.getColumnIndex('password');
    const username = rs.isColumnNull(userIdx) ? null : rs.getString(userIdx);
    const password = rs.isColumnNull(passIdx) ? null : rs.getString(passIdx);
    return {
      catalogId: rs.getString(rs.getColumnIndex('catalog_id')),
      name: rs.getString(rs.getColumnIndex('name')),
      baseUrl: rs.getString(rs.getColumnIndex('base_url')),
      username,
      password,
      createdAt: rs.getLong(rs.getColumnIndex('created_at')),
      updatedAt: rs.getLong(rs.getColumnIndex('updated_at')),
    };
  }
}

export class ArkDataReplaceRuleDao implements ReplaceRuleDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  async listAll(): Promise<ReplaceRuleRecord[]> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('replace_rules');
    preds.orderByAsc('sort_order');
    const rs = await db.query(preds);
    const out: ReplaceRuleRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push(this.readRow(rs));
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async listActive(): Promise<ReplaceRuleRecord[]> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('replace_rules');
    preds.equalTo('deleted', 0);
    preds.orderByAsc('sort_order');
    const rs = await db.query(preds);
    const out: ReplaceRuleRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push(this.readRow(rs));
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async upsert(rule: ReplaceRuleRecord): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      id: rule.id,
      name: rule.name,
      group_name: rule.groupName,
      pattern: rule.pattern,
      replacement: rule.replacement,
      is_regex: rule.isRegex ? 1 : 0,
      enabled: rule.enabled ? 1 : 0,
      scope: rule.scope,
      exclude_scope: rule.excludeScope,
      apply_to_title: rule.applyToTitle ? 1 : 0,
      apply_to_content: rule.applyToContent ? 1 : 0,
      sort_order: rule.sortOrder,
      created_at: rule.createdAt,
      updated_at: rule.updatedAt,
      deleted: rule.deleted ? 1 : 0,
    };
    const preds = new relationalStore.RdbPredicates('replace_rules');
    preds.equalTo('id', rule.id);
    const updated = await db.update(bucket, preds);
    if (updated <= 0) {
      await db.insert('replace_rules', bucket);
    }
  }

  async upsertAll(rules: ReplaceRuleRecord[]): Promise<void> {
    for (let i = 0; i < rules.length; i++) {
      await this.upsert(rules[i]);
    }
  }

  async setEnabled(id: string, enabled: boolean, updatedAt: number): Promise<void> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('replace_rules');
    preds.equalTo('id', id);
    await db.update({ enabled: enabled ? 1 : 0, updated_at: updatedAt }, preds);
  }

  async softDelete(id: string, updatedAt: number): Promise<void> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('replace_rules');
    preds.equalTo('id', id);
    await db.update({ deleted: 1, updated_at: updatedAt }, preds);
  }

  async isBookReplaceEnabled(bookId: string): Promise<boolean> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('book_replace_prefs');
    preds.equalTo('book_id', bookId);
    const rs = await db.query(preds);
    try {
      if (rs.goToFirstRow()) {
        return rs.getLong(rs.getColumnIndex('enabled')) !== 0;
      }
      return true;
    } finally {
      rs.close();
    }
  }

  async setBookReplaceEnabled(bookId: string, enabled: boolean): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      book_id: bookId,
      enabled: enabled ? 1 : 0,
    };
    const preds = new relationalStore.RdbPredicates('book_replace_prefs');
    preds.equalTo('book_id', bookId);
    const updated = await db.update(bucket, preds);
    if (updated <= 0) {
      await db.insert('book_replace_prefs', bucket);
    }
  }

  async deleteBookReplacePref(bookId: string): Promise<void> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('book_replace_prefs');
    preds.equalTo('book_id', bookId);
    await db.delete(preds);
  }

  private readRow(rs: relationalStore.ResultSet): ReplaceRuleRecord {
    return {
      id: rs.getString(rs.getColumnIndex('id')),
      name: rs.getString(rs.getColumnIndex('name')),
      groupName: rs.getString(rs.getColumnIndex('group_name')),
      pattern: rs.getString(rs.getColumnIndex('pattern')),
      replacement: rs.getString(rs.getColumnIndex('replacement')),
      isRegex: rs.getLong(rs.getColumnIndex('is_regex')) !== 0,
      enabled: rs.getLong(rs.getColumnIndex('enabled')) !== 0,
      scope: rs.getString(rs.getColumnIndex('scope')),
      excludeScope: rs.getString(rs.getColumnIndex('exclude_scope')),
      applyToTitle: rs.getLong(rs.getColumnIndex('apply_to_title')) !== 0,
      applyToContent: rs.getLong(rs.getColumnIndex('apply_to_content')) !== 0,
      sortOrder: rs.getLong(rs.getColumnIndex('sort_order')),
      createdAt: rs.getLong(rs.getColumnIndex('created_at')),
      updatedAt: rs.getLong(rs.getColumnIndex('updated_at')),
      deleted: rs.getLong(rs.getColumnIndex('deleted')) !== 0,
    };
  }
}

export class ArkDataCustomThemeDao implements CustomThemeDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  async listAll(): Promise<CustomThemeRecord[]> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('custom_themes');
    preds.orderByAsc('created_at');
    const rs = await db.query(preds);
    const out: CustomThemeRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push(this.readRow(rs));
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async listActive(): Promise<CustomThemeRecord[]> {
    const all = await this.listAll();
    return all.filter((t: CustomThemeRecord) => !t.deleted);
  }

  async getById(themeId: string): Promise<CustomThemeRecord | null> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('custom_themes');
    preds.equalTo('theme_id', themeId);
    const rs = await db.query(preds);
    try {
      if (rs.goToFirstRow()) {
        return this.readRow(rs);
      }
      return null;
    } finally {
      rs.close();
    }
  }

  async upsert(record: CustomThemeRecord): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      theme_id: record.themeId,
      name: record.name,
      background_hex: record.backgroundHex,
      text_hex: record.textHex,
      secondary_text_hex: record.secondaryTextHex,
      accent_hex: record.accentHex,
      is_dark: record.isDark ? 1 : 0,
      created_at: record.createdAt,
      updated_at: record.updatedAt,
      deleted: record.deleted ? 1 : 0,
    };
    const preds = new relationalStore.RdbPredicates('custom_themes');
    preds.equalTo('theme_id', record.themeId);
    const updated = await db.update(bucket, preds);
    if (updated <= 0) {
      await db.insert('custom_themes', bucket);
    }
  }

  async upsertAll(records: CustomThemeRecord[]): Promise<void> {
    for (let i = 0; i < records.length; i++) {
      await this.upsert(records[i]);
    }
  }

  async softDelete(themeId: string, updatedAt: number): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      deleted: 1,
      updated_at: updatedAt,
    };
    const preds = new relationalStore.RdbPredicates('custom_themes');
    preds.equalTo('theme_id', themeId);
    await db.update(bucket, preds);
  }

  private readRow(rs: relationalStore.ResultSet): CustomThemeRecord {
    return {
      themeId: rs.getString(rs.getColumnIndex('theme_id')),
      name: rs.getString(rs.getColumnIndex('name')),
      backgroundHex: rs.getString(rs.getColumnIndex('background_hex')),
      textHex: rs.getString(rs.getColumnIndex('text_hex')),
      secondaryTextHex: rs.getString(rs.getColumnIndex('secondary_text_hex')),
      accentHex: rs.getString(rs.getColumnIndex('accent_hex')),
      isDark: rs.getLong(rs.getColumnIndex('is_dark')) !== 0,
      createdAt: rs.getLong(rs.getColumnIndex('created_at')),
      updatedAt: rs.getLong(rs.getColumnIndex('updated_at')),
      deleted: rs.getLong(rs.getColumnIndex('deleted')) !== 0,
    };
  }
}
