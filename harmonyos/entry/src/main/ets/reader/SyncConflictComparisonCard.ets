import { SyncConflictSummary } from 'core_model';

/**
 * Side-by-side WebDAV progress conflict comparison card (Anx-Reader aligned):
 * displays Local vs Remote device name, chapter/page, progress %, and timestamp.
 */
@Component
export struct SyncConflictComparisonCard {
  @Prop summary: SyncConflictSummary = {
    local: {
      deviceName: '本机',
      chapterLabel: '当前章节',
      progressPercent: 0,
      updatedAtMs: 0,
      formattedTime: '未知时间',
    },
    remote: {
      deviceName: '其他设备',
      chapterLabel: '云端进度',
      progressPercent: 0,
      updatedAtMs: 0,
      formattedTime: '未知时间',
    },
  };
  onAcceptRemote: () => void = () => {};
  onKeepLocal: () => void = () => {};

  build() {
    Column({ space: 8 }) {
      Text('检测到云端更新的阅读进度')
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor('#1C1917')
        .width('100%')

      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(`本机 · ${this.summary.local.deviceName}`)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#57534E')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.summary.local.chapterLabel)
            .fontSize(12)
            .fontColor('#1C1917')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`${this.summary.local.progressPercent}% · ${this.summary.local.formattedTime}`)
            .fontSize(11)
            .fontColor('#78716C')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text(`云端 · ${this.summary.remote.deviceName}`)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#1B88EE')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.summary.remote.chapterLabel)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#1C1917')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`${this.summary.remote.progressPercent}% · ${this.summary.remote.formattedTime}`)
            .fontSize(11)
            .fontColor('#78716C')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      Divider()
        .strokeWidth(0.5)
        .color('#E7E5E4')

      Row({ space: 10 }) {
        Blank()
        Button('保留本机')
          .height(32)
          .fontSize(12)
          .fontColor('#57534E')
          .backgroundColor('#F5F5F4')
          .borderRadius(16)
          .padding({ left: 14, right: 14 })
          .onClick(() => {
            this.onKeepLocal();
          })
        Button('使用云端进度')
          .height(32)
          .fontSize(12)
          .fontColor('#FFFFFF')
          .backgroundColor('#1B88EE')
          .borderRadius(16)
          .padding({ left: 14, right: 14 })
          .onClick(() => {
            this.onAcceptRemote();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor('#FFFBEB')
    .borderRadius(14)
    .border({ width: 0.5, color: '#FDE68A' })
    .shadow({ radius: 10, color: '#26000000', offsetX: 0, offsetY: 3 })
  }
}
