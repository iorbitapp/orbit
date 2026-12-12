import { OrbitViewModel } from '../../core/storage/OrbitViewModel';
import { SessionResultDto, DeductionDto } from '../../core/models/OrbitModels';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, PrimaryButton, GhostButton, ScreenHeader, SectionTitle, StatusPill } from '../../ui/components/Components';

/** 结果卡：扣除明细 + 申诉（提交后不可变审计） */
@Component
export struct ResultScreen {
  result: SessionResultDto | undefined = undefined;
  @State showAppeal: boolean = false;
  @State appealEventId: string = '';
  @State appealReason: string = '误判';
  @State appealNote: string = '';
  onBack: () => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();

  private deductions(): DeductionDto[] { return this.result?.deductions ?? []; }

  private async submitAppeal(): Promise<void> {
    if (this.appealEventId === '') { return; }
    await this.vm.submitAppeal(this.appealEventId, this.appealReason, this.appealNote);
    this.showAppeal = false;
  }

  build() {
    Stack() {
      Column() {
        ScreenHeader({ title: '本次结算', onBack: () => this.onBack() })

        Scroll() {
          Column() {
            GlassCard() {
              Row() {
                Text('结算完成').fontSize(18).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.ink).layoutWeight(1)
                StatusPill({ text: this.result?.status ?? 'SETTLED' })
              }
              .width('100%')
              this.metricRow('扣除 D', (this.result?.deducted ?? 0).toString(), OrbitTheme.error)
              this.metricRow('提前结束扣除 X', (this.result?.exitDeducted ?? 0).toString(), OrbitTheme.error)
              this.metricRow('返还 R', (this.result?.released ?? 0).toString(), OrbitTheme.mint)
              this.metricRow('奖励 B', (this.result?.rewarded ?? 0).toString(), OrbitTheme.mint)
              this.metricRow('结算前', (this.result?.before?.available ?? 0).toString(), OrbitTheme.subInk)
              this.metricRow('结算后', (this.result?.after?.available ?? 0).toString(), OrbitTheme.indigo)
              if (this.result?.protectionReason) {
                Text('保护原因：' + this.result!.protectionReason)
                  .fontSize(13)
                  .fontColor(OrbitTheme.mint)
                  .margin({ top: 10 })
              }
            }

            Column() {
              SectionTitle('扣除明细')
              GlassCard() {
                if (this.deductions().length === 0) {
                  Text('计时模式无应用事件扣除，本次无违规明细。')
                    .fontSize(14)
                    .fontColor(OrbitTheme.subInk)
                } else {
                  ForEach(this.deductions(), (d: DeductionDto) => {
                    Row() {
                      Column() {
                        Text(d.category).fontSize(14).fontColor(OrbitTheme.ink)
                        Text(d.reasonCode ?? '违规扣除').fontSize(12).fontColor(OrbitTheme.subInk).margin({ top: 3 })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      Text('-' + d.amount.toString()).fontSize(15).fontColor(OrbitTheme.error)
                      Text('申诉')
                        .fontSize(13)
                        .fontColor(OrbitTheme.indigo)
                        .margin({ left: 12 })
                        .onClick(() => {
                          this.appealEventId = d.eventId;
                          this.showAppeal = true;
                        })
                    }
                    .width('100%')
                    .padding({ top: 8, bottom: 8 })
                  }, (d: DeductionDto) => d.eventId)
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ top: 20 })

            Column() {
              PrimaryButton({ text: '完成', action: () => this.onBack() })
            }
              .margin({ top: 24, bottom: 32 })
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')

      if (this.showAppeal) {
        Column() {
          Column()
            .width('100%')
            .layoutWeight(1)
            .backgroundColor('#66000000')
            .onClick(() => { this.showAppeal = false; })
          Scroll() {
            Column() {
              Text('发起申诉').fontSize(18).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.ink)
              Text('申诉提交后不可变，可追溯。').fontSize(13).fontColor(OrbitTheme.subInk).margin({ top: 8 })
              TextInput({ placeholder: '申诉原因' })
                .height(48)
                .backgroundColor(OrbitTheme.surfaceVariant)
                .borderRadius(OrbitTheme.r14)
                .margin({ top: 14 })
                .onChange((v: string) => { this.appealReason = v; })
              TextInput({ placeholder: '补充说明（可选）' })
                .height(48)
                .backgroundColor(OrbitTheme.surfaceVariant)
                .borderRadius(OrbitTheme.r14)
                .margin({ top: 10 })
                .onChange((v: string) => { this.appealNote = v; })
              Column() {
                PrimaryButton({ text: '提交申诉', action: () => { this.submitAppeal(); } })
              }
                .margin({ top: 20 })
              Column() {
                GhostButton({ text: '取消', action: () => { this.showAppeal = false; } })
              }
                .margin({ top: 10 })
            }
            .width('100%')
            .padding(20)
            .alignItems(HorizontalAlign.Start)
            .backgroundColor(Color.White)
            .borderRadius(24)
            .constraintSize({ maxHeight: 560 })
          }
          .width('100%')
          .padding({ left: 24, right: 24, bottom: 40 })
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  metricRow(label: string, value: string, color: string) {
    Row() {
      Text(label).fontSize(14).fontColor(OrbitTheme.subInk).layoutWeight(1)
      Text(value).fontSize(15).fontWeight(FontWeight.Medium).fontColor(color)
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }
}
