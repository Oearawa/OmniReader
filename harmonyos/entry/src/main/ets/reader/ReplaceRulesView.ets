import {
  ReplaceRuleApplyResult,
  ReplaceRuleContext,
  ReplaceRuleEngine,
  ReplaceRuleRecord,
} from 'core_model';
import {
  OMNI_SHAPES,
  OMNI_SPACING,
  OmniSurfacePalette,
  omniToWeReadPalette,
  resolveOmniSurfacePalette,
} from '../common/OmniDesignTokens';
import { OmniGroupedCard, OmniPressable } from '../common/OmniPrimitives';
import { WeReadLineIcon } from '../common/WeReadIcons';
import {
  APP_IS_DARK_STORAGE_KEY,
  WEREAD_TOKENS,
  WeReadPalette,
  WeReadPrimaryPillButton,
  WeReadTonalPillButton,
  weReadAccentSoftBg,
} from '../common/WeReadTheme';
import {
  BOTTOM_SAFE_AREA_VP_KEY,
  TOP_SAFE_AREA_VP_KEY,
  resolveTopSafeAreaPaddingVp,
} from '../common/WindowSystemBarHelper';

@Component
export struct ReplaceRulesView {
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @StorageProp(APP_IS_DARK_STORAGE_KEY) appIsDark: boolean = false;

  private surfacePal(): OmniSurfacePalette {
    return resolveOmniSurfacePalette(this.appIsDark);
  }

  private pal(): WeReadPalette {
    return omniToWeReadPalette(this.surfacePal());
  }

  @Prop rules: ReplaceRuleRecord[] = [];
  @Prop currentBookId: string = '';
  @Prop currentBookTitle: string = '';
  @Prop bookReplaceEnabled: boolean = true;

  onToggleBookReplaceEnabled: (enabled: boolean) => void = () => {};
  onUpsertRule: (rule: ReplaceRuleRecord) => void = () => {};
  onToggleRuleEnabled: (id: string, enabled: boolean) => void = () => {};
  onDeleteRule: (id: string) => void = () => {};
  onImportRules: (rules: ReplaceRuleRecord[]) => void = () => {};
  onExportJson: (json: string) => void = () => {};
  onDismiss: () => void = () => {};

  @State selectedGroup: string = '';
  @State editingMode: boolean = false;
  @State editId: string = '';
  @State editName: string = '';
  @State editGroupName: string = '';
  @State editPattern: string = '';
  @State editReplacement: string = '';
  @State editIsRegex: boolean = true;
  @State editApplyToContent: boolean = true;
  @State editApplyToTitle: boolean = false;
  @State editScope: string = '';
  @State editExcludeScope: string = '';
  @State editSortOrder: number = 0;
  @State editCreatedAt: number = 0;
  @State sampleInput: string = '第一章 （求月票）测试正文\n请记住本站域名:example.com\n[[OMNI_IMG:fig_01|alt=插图请记住本站域名]]\n正文继续。';

  @State showImportPanel: boolean = false;
  @State importRawJson: string = '';
  @State statusNotice: string = '';

  private activeRules(): ReplaceRuleRecord[] {
    const out: ReplaceRuleRecord[] = [];
    for (let i = 0; i < this.rules.length; i++) {
      if (!this.rules[i].deleted) {
        out.push(this.rules[i]);
      }
    }
    return out;
  }

  private availableGroups(): string[] {
    const active = this.activeRules();
    const seen = new Set<string>();
    const out: string[] = [];
    for (let i = 0; i < active.length; i++) {
      const g = active[i].groupName.trim();
      if (g.length > 0 && !seen.has(g)) {
        seen.add(g);
        out.push(g);
      }
    }
    return out;
  }

  private visibleRules(): ReplaceRuleRecord[] {
    const active = this.activeRules();
    if (this.selectedGroup.length === 0) {
      return active;
    }
    const out: ReplaceRuleRecord[] = [];
    for (let i = 0; i < active.length; i++) {
      if (active[i].groupName.trim() === this.selectedGroup) {
        out.push(active[i]);
      }
    }
    return out;
  }

  private startNewRule(prefillScope: string, prefillGroup: string, prefillName: string): void {
    const now = Date.now();
    this.editId = `rr-${now}`;
    this.editName = prefillName;
    this.editGroupName = prefillGroup;
    this.editPattern = '';
    this.editReplacement = '';
    this.editIsRegex = true;
    this.editApplyToContent = true;
    this.editApplyToTitle = false;
    this.editScope = prefillScope;
    this.editExcludeScope = '';
    this.editSortOrder = this.activeRules().length * 10;
    this.editCreatedAt = now;
    this.editingMode = true;
  }

  private startEditRule(rule: ReplaceRuleRecord): void {
    this.editId = rule.id;
    this.editName = rule.name;
    this.editGroupName = rule.groupName;
    this.editPattern = rule.pattern;
    this.editReplacement = rule.replacement;
    this.editIsRegex = rule.isRegex;
    this.editApplyToContent = rule.applyToContent;
    this.editApplyToTitle = rule.applyToTitle;
    this.editScope = rule.scope;
    this.editExcludeScope = rule.excludeScope;
    this.editSortOrder = rule.sortOrder;
    this.editCreatedAt = rule.createdAt;
    this.editingMode = true;
  }

  private currentRegexError(): string | null {
    if (!this.editIsRegex || this.editPattern.length === 0) {
      return null;
    }
    return ReplaceRuleEngine.validateRegex(this.editPattern);
  }

  private computeSandboxPreview(): ReplaceRuleApplyResult {
    const now = Date.now();
    const draft: ReplaceRuleRecord = {
      id: this.editId.length > 0 ? this.editId : 'draft',
      name: this.editName.trim().length > 0 ? this.editName.trim() : '未命名规则',
      groupName: this.editGroupName.trim(),
      pattern: this.editPattern,
      replacement: this.editReplacement,
      isRegex: this.editIsRegex,
      enabled: true,
      scope: this.editScope.trim(),
      excludeScope: this.editExcludeScope.trim(),
      applyToTitle: this.editApplyToTitle,
      applyToContent: this.editApplyToContent,
      sortOrder: this.editSortOrder,
      createdAt: this.editCreatedAt > 0 ? this.editCreatedAt : now,
      updatedAt: now,
      deleted: false,
    };
    const firstScope = this.editScope.trim().split(',')[0] ?? '';
    const ctx: ReplaceRuleContext = {
      bookTitle: this.currentBookTitle.length > 0 ? this.currentBookTitle : firstScope,
      bookId: this.currentBookId,
      sourceId: '',
      target: this.editApplyToContent ? 'content' : 'title',
    };
    return ReplaceRuleEngine.applyToText(this.sampleInput, [draft], ctx, -1);
  }

  private saveEditedRule(): void {
    const now = Date.now();
    const rule: ReplaceRuleRecord = {
      id: this.editId.length > 0 ? this.editId : `rr-${now}`,
      name: this.editName.trim().length > 0 ? this.editName.trim() : '未命名规则',
      groupName: this.editGroupName.trim(),
      pattern: this.editPattern,
      replacement: this.editReplacement,
      isRegex: this.editIsRegex,
      enabled: true,
      scope: this.editScope.trim(),
      excludeScope: this.editExcludeScope.trim(),
      applyToTitle: this.editApplyToTitle,
      applyToContent: this.editApplyToContent,
      sortOrder: this.editSortOrder,
      createdAt: this.editCreatedAt > 0 ? this.editCreatedAt : now,
      updatedAt: now,
      deleted: false,
    };
    this.onUpsertRule(rule);
    this.editingMode = false;
    this.statusNotice = `已保存规则：${rule.name}`;
  }

  build() {
    Column() {
      // Top Bar
      Row() {
        Row({ space: OMNI_SPACING.inlineDefault }) {
          WeReadLineIcon({
            iconName: 'filterPurify',
            iconSize: 20,
            iconColor: this.surfacePal().accent,
            strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
          })
          Column({ space: OMNI_SPACING.space025 }) {
            Text('替换净化规则')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.surfacePal().inkPrimary)
            Text(`已启用 ${this.activeRules().filter((r: ReplaceRuleRecord) => r.enabled).length} / ${this.activeRules().length} 条 · 自动保护插图标记`)
              .fontSize(11)
              .fontColor(this.surfacePal().inkSecondary)
          }
          .alignItems(HorizontalAlign.Start)
        }
        Blank()
        Button() {
          WeReadLineIcon({
            iconName: 'close',
            iconSize: 20,
            iconColor: this.surfacePal().inkPrimary,
            strokeWidthPx: WEREAD_TOKENS.iconStrokeWidth,
          })
        }
        .type(ButtonType.Normal)
        .backgroundColor(Color.Transparent)
        .width(40)
        .height(40)
        .onClick(() => {
          if (this.editingMode) {
            this.editingMode = false;
          } else {
            this.onDismiss();
          }
        })
      }
      .width('100%')
      .padding({
        left: OMNI_SPACING.insetDefault,
        right: OMNI_SPACING.insetCompact,
        top: resolveTopSafeAreaPaddingVp(this.topSafeAreaVp, OMNI_SPACING.insetCompact),
        bottom: 10,
      })
      .backgroundColor(this.surfacePal().paperSurface)

      Divider().strokeWidth(OMNI_SHAPES.hairlineWidth).color(this.surfacePal().inkHairline)

      if (this.editingMode) {
        this.EditorBody()
      } else {
        this.ListBody()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.surfacePal().paperCanvas)
  }

  @Builder
  ListBody() {
    Scroll() {
      Column({ space: OMNI_SPACING.stackCard }) {
        // Per-book switch when opened inside Reader
        if (this.currentBookId.length > 0) {
          OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 14 }) {
            Column({ space: 10 }) {
              Row() {
                Column({ space: OMNI_SPACING.space025 }) {
                  Text('本书启用替换净化')
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.surfacePal().inkPrimary)
                  if (this.currentBookTitle.length > 0) {
                    Text(`当前书籍：《${this.currentBookTitle}》`)
                      .fontSize(12)
                      .fontColor(this.surfacePal().inkSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.bookReplaceEnabled })
                  .selectedColor(this.surfacePal().accent)
                  .onChange((isOn: boolean) => {
                    this.onToggleBookReplaceEnabled(isOn);
                  })
              }
              .width('100%')

              if (this.currentBookTitle.length > 0) {
                WeReadTonalPillButton({
                  label: '为本书新建规则',
                  leadingIcon: 'plus',
                  active: true,
                  isDark: this.appIsDark,
                  onTap: () => {
                    this.startNewRule(this.currentBookTitle, '单书规则', `${this.currentBookTitle}净化`);
                  },
                })
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }
        }

        // Action pills
        Scroll() {
          Row({ space: OMNI_SPACING.inlineDefault }) {
            WeReadPrimaryPillButton({
              label: '新建规则',
              leadingIcon: 'plus',
              isDark: this.appIsDark,
              onTap: () => {
                this.startNewRule('', this.selectedGroup, '');
              },
            })

            WeReadTonalPillButton({
              label: '导入规则 JSON',
              isDark: this.appIsDark,
              onTap: () => {
                this.showImportPanel = !this.showImportPanel;
              },
            })

            WeReadTonalPillButton({
              label: '加载常用模板',
              isDark: this.appIsDark,
              onTap: () => {
                const presets = ReplaceRuleEngine.defaultPresetRules();
                this.onImportRules(presets);
                this.statusNotice = `已加载 ${presets.length} 条常用模板（默认关闭）`;
              },
            })

            WeReadTonalPillButton({
              label: '导出 JSON',
              isEnabled: this.activeRules().length > 0,
              isDark: this.appIsDark,
              onTap: () => {
                const active = this.activeRules();
                this.onExportJson(ReplaceRuleEngine.exportReplaceRulesJson(active));
                this.statusNotice = `已复制 ${active.length} 条规则 JSON 到剪贴板`;
              },
            })
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        if (this.statusNotice.length > 0) {
          Text(this.statusNotice)
            .fontSize(12)
            .fontColor(this.surfacePal().accent)
            .width('100%')
        }

        if (this.showImportPanel) {
          OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 14 }) {
            Column({ space: 10 }) {
              Text('导入替换净化规则 JSON')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().inkPrimary)
              TextArea({ text: this.importRawJson, placeholder: '粘贴替换规则 JSON' })
                .height(96)
                .width('100%')
                .fontSize(12)
                .fontColor(this.surfacePal().inkPrimary)
                .placeholderColor(this.surfacePal().inkSecondary)
                .borderRadius(OMNI_SHAPES.radiusControl)
                .backgroundColor(this.pal().controlBg)
                .onChange((val: string) => {
                  this.importRawJson = val;
                })
              Row({ space: OMNI_SPACING.inlineDefault }) {
                WeReadPrimaryPillButton({
                  label: '确认导入',
                  isEnabled: this.importRawJson.trim().length > 0,
                  isDark: this.appIsDark,
                  onTap: () => {
                    const report = ReplaceRuleEngine.parseReplaceRulesJson(this.importRawJson);
                    if (report.imported.length > 0) {
                      this.onImportRules(report.imported);
                    }
                    this.statusNotice = `已导入 ${report.imported.length} 条规则，忽略 ${report.rejectedCount} 条无效项`;
                    this.importRawJson = '';
                    this.showImportPanel = false;
                  },
                })
                WeReadTonalPillButton({
                  label: '取消',
                  isDark: this.appIsDark,
                  onTap: () => {
                    this.showImportPanel = false;
                  },
                })
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }
        }

        // Group filter pills
        if (this.availableGroups().length > 0) {
          Scroll() {
            Row({ space: OMNI_SPACING.inlineDefault }) {
              this.GroupPill('全部分组', this.selectedGroup.length === 0, () => {
                this.selectedGroup = '';
              })
              ForEach(this.availableGroups(), (g: string) => {
                this.GroupPill(g, this.selectedGroup === g, () => {
                  this.selectedGroup = this.selectedGroup === g ? '' : g;
                })
              }, (g: string) => g)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }

        if (this.visibleRules().length === 0) {
          OmniGroupedCard({ isDark: this.appIsDark, paddingVp: OMNI_SPACING.insetDefault }) {
            Text('暂无替换净化规则。可点击「新建规则」「加载常用模板」或「导入规则 JSON」。')
              .fontSize(13)
              .fontColor(this.surfacePal().inkSecondary)
              .width('100%')
          }
        } else {
          ForEach(this.visibleRules(), (rule: ReplaceRuleRecord) => {
            OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 0 }) {
              Row({ space: 10 }) {
                Column({ space: OMNI_SPACING.space050 }) {
                  Row({ space: 6 }) {
                    Text(rule.name.length > 0 ? rule.name : '未命名规则')
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.surfacePal().inkPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (rule.groupName.length > 0) {
                      Text(rule.groupName)
                        .fontSize(10)
                        .fontColor(this.surfacePal().inkSecondary)
                        .backgroundColor(this.pal().controlBg)
                        .borderRadius(OMNI_SHAPES.radiusXs)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    }
                    Text(rule.isRegex ? '正则' : '普通')
                      .fontSize(10)
                      .fontColor(this.surfacePal().accent)
                      .backgroundColor(weReadAccentSoftBg(this.pal()))
                      .borderRadius(OMNI_SHAPES.radiusXs)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  }
                  Text(`匹配：${rule.pattern}`)
                    .fontSize(12)
                    .fontColor(this.surfacePal().inkSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (rule.scope.length > 0) {
                    Text(`作用范围：${rule.scope}`)
                      .fontSize(11)
                      .fontColor(this.surfacePal().inkSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                .onClick(() => {
                  this.startEditRule(rule);
                })

                Column({ space: OMNI_SPACING.space050 }) {
                  Toggle({ type: ToggleType.Switch, isOn: rule.enabled })
                    .selectedColor(this.surfacePal().accent)
                    .onChange((isOn: boolean) => {
                      this.onToggleRuleEnabled(rule.id, isOn);
                    })
                  OmniPressable({
                    onTap: () => {
                      this.onDeleteRule(rule.id);
                    },
                  }) {
                    Text('删除')
                      .fontSize(11)
                      .fontColor(this.surfacePal().danger)
                      .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                  }
                }
                .alignItems(HorizontalAlign.End)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: OMNI_SPACING.insetCompact, bottom: OMNI_SPACING.insetCompact })
            }
          }, (rule: ReplaceRuleRecord) => `${rule.id}_${rule.enabled}_${rule.updatedAt}`)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 14, bottom: OMNI_SPACING.space300 + this.bottomSafeAreaVp })
      .width('100%')
    }
    .align(Alignment.TopStart)
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  EditorBody() {
    Scroll() {
      Column({ space: OMNI_SPACING.stackCard }) {
        Text('编辑替换净化规则')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.surfacePal().inkPrimary)

        TextInput({ text: this.editName, placeholder: '规则名称' })
          .height(42)
          .fontColor(this.surfacePal().inkPrimary)
          .placeholderColor(this.surfacePal().inkSecondary)
          .borderRadius(OMNI_SHAPES.radiusControl)
          .backgroundColor(this.pal().controlBg)
          .onChange((v: string) => { this.editName = v; })

        TextInput({ text: this.editGroupName, placeholder: '分组（可选）' })
          .height(42)
          .fontColor(this.surfacePal().inkPrimary)
          .placeholderColor(this.surfacePal().inkSecondary)
          .borderRadius(OMNI_SHAPES.radiusControl)
          .backgroundColor(this.pal().controlBg)
          .onChange((v: string) => { this.editGroupName = v; })

        TextInput({ text: this.editPattern, placeholder: '匹配规则' })
          .height(42)
          .fontColor(this.surfacePal().inkPrimary)
          .placeholderColor(this.surfacePal().inkSecondary)
          .borderRadius(OMNI_SHAPES.radiusControl)
          .backgroundColor(this.pal().controlBg)
          .onChange((v: string) => { this.editPattern = v; })

        if (this.currentRegexError() !== null) {
          Text(`正则表达式无效：${this.currentRegexError() ?? ''}`)
            .fontSize(12)
            .fontColor(this.surfacePal().danger)
            .width('100%')
        }

        TextInput({ text: this.editReplacement, placeholder: '替换为（留空表示删除）' })
          .height(42)
          .fontColor(this.surfacePal().inkPrimary)
          .placeholderColor(this.surfacePal().inkSecondary)
          .borderRadius(OMNI_SHAPES.radiusControl)
          .backgroundColor(this.pal().controlBg)
          .onChange((v: string) => { this.editReplacement = v; })

        Row({ space: OMNI_SPACING.inlineRelaxed }) {
          Row({ space: OMNI_SPACING.space050 }) {
            Toggle({ type: ToggleType.Checkbox, isOn: this.editIsRegex })
              .selectedColor(this.surfacePal().accent)
              .onChange((v: boolean) => { this.editIsRegex = v; })
            Text('正则').fontSize(13).fontColor(this.surfacePal().inkPrimary)
          }
          Row({ space: OMNI_SPACING.space050 }) {
            Toggle({ type: ToggleType.Checkbox, isOn: this.editApplyToContent })
              .selectedColor(this.surfacePal().accent)
              .onChange((v: boolean) => { this.editApplyToContent = v; })
            Text('正文').fontSize(13).fontColor(this.surfacePal().inkPrimary)
          }
          Row({ space: OMNI_SPACING.space050 }) {
            Toggle({ type: ToggleType.Checkbox, isOn: this.editApplyToTitle })
              .selectedColor(this.surfacePal().accent)
              .onChange((v: boolean) => { this.editApplyToTitle = v; })
            Text('标题').fontSize(13).fontColor(this.surfacePal().inkPrimary)
          }
        }
        .width('100%')

        TextInput({ text: this.editScope, placeholder: '作用范围（书名，逗号分隔，留空全局）' })
          .height(42)
          .fontColor(this.surfacePal().inkPrimary)
          .placeholderColor(this.surfacePal().inkSecondary)
          .borderRadius(OMNI_SHAPES.radiusControl)
          .backgroundColor(this.pal().controlBg)
          .onChange((v: string) => { this.editScope = v; })

        TextInput({ text: this.editExcludeScope, placeholder: '排除范围（可选）' })
          .height(42)
          .fontColor(this.surfacePal().inkPrimary)
          .placeholderColor(this.surfacePal().inkSecondary)
          .borderRadius(OMNI_SHAPES.radiusControl)
          .backgroundColor(this.pal().controlBg)
          .onChange((v: string) => { this.editExcludeScope = v; })

        // Live test sandbox card
        OmniGroupedCard({ isDark: this.appIsDark, paddingVp: 14 }) {
          Column({ space: OMNI_SPACING.inlineDefault }) {
            Row() {
              Text('实时测试预览')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.surfacePal().inkPrimary)
              Blank()
              Text(
                this.computeSandboxPreview().invalidRuleIds.length > 0
                  ? '正则无效'
                  : (this.computeSandboxPreview().appliedRuleIds.length > 0 ? '已命中替换' : '未命中'),
              )
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(
                  this.computeSandboxPreview().invalidRuleIds.length > 0
                    ? this.surfacePal().danger
                    : (this.computeSandboxPreview().appliedRuleIds.length > 0 ? this.surfacePal().accent : this.surfacePal().inkSecondary),
                )
                .backgroundColor(
                  this.computeSandboxPreview().invalidRuleIds.length > 0
                    ? (this.appIsDark ? '#3A1E20' : '#FCE8E6')
                    : this.pal().controlBg,
                )
                .borderRadius(OMNI_SHAPES.radiusCover)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            }
            .width('100%')

            TextArea({ text: this.sampleInput, placeholder: '输入测试文本' })
              .height(84)
              .width('100%')
              .fontSize(12)
              .fontColor(this.surfacePal().inkPrimary)
              .placeholderColor(this.surfacePal().inkSecondary)
              .borderRadius(OMNI_SHAPES.radiusControl)
              .backgroundColor(this.pal().controlBg)
              .onChange((v: string) => { this.sampleInput = v; })

            Text('净化结果：')
              .fontSize(12)
              .fontColor(this.surfacePal().inkSecondary)
              .width('100%')

            Text(this.computeSandboxPreview().text)
              .fontSize(13)
              .fontColor(this.surfacePal().inkPrimary)
              .width('100%')
              .padding(10)
              .backgroundColor(this.pal().controlBg)
              .borderRadius(OMNI_SHAPES.radiusControl)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
        }

        Row({ space: 10 }) {
          Column() {
            WeReadPrimaryPillButton({
              label: '保存规则',
              fullWidth: true,
              isEnabled: this.editPattern.length > 0 && this.currentRegexError() === null,
              isDark: this.appIsDark,
              onTap: () => {
                this.saveEditedRule();
              },
            })
          }
          .layoutWeight(1)

          Column() {
            WeReadTonalPillButton({
              label: '取消',
              fullWidth: true,
              isDark: this.appIsDark,
              onTap: () => {
                this.editingMode = false;
              },
            })
          }
          .layoutWeight(1)
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: OMNI_SPACING.insetDefault, right: OMNI_SPACING.insetDefault, top: 14, bottom: OMNI_SPACING.space300 + this.bottomSafeAreaVp })
      .width('100%')
    }
    .align(Alignment.TopStart)
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  GroupPill(label: string, selected: boolean, onTap: () => void) {
    Text(label)
      .fontSize(12)
      .fontWeight(selected ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(selected ? this.surfacePal().accent : this.surfacePal().inkPrimary)
      .backgroundColor(selected ? weReadAccentSoftBg(this.pal()) : this.surfacePal().paperSurface)
      .borderRadius(OMNI_SHAPES.radiusPill)
      .border({
        width: OMNI_SHAPES.hairlineWidth,
        color: selected ? this.surfacePal().accent : this.surfacePal().inkHairline,
      })
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .onClick(() => {
        onTap();
      })
  }
}
