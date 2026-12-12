import { OrbitViewModel, OrbitSnapshot } from '../../core/storage/OrbitViewModel';
import { FocusHourDto, DailyRecordDto } from '../../core/models/OrbitModels';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, ScreenHeader, EmptyView, SectionTitle } from '../../ui/components/Components';
import { dayLabel } from '../../core/util/Time';

/** 记录：近 7 日、专注概览、洞察趋势、最佳专注时段 */
@Component
export struct RecordsScreen {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  @State days: number = 7;

  private vm: OrbitViewModel = OrbitViewModel.shared();

  aboutToAppear(): void { this.refresh(); }

  private async refresh(): Promise<void> {
    await this.vm.refresh();
    this.snapshot = this.vm.makeSnapshot();
  }

  private changePct(): number | undefined {
    return this.snapshot.insights?.trend.focusChangePct;
  }

  private bestHours(): FocusHourDto[] {
    return this.snapshot.insights?.bestFocusHours ?? [];
  }

  build() {
    Column() {
      ScreenHeader({ title: '记录', subtitle: '近 7 日专注与洞察' })

      Scroll() {
        Column() {
          // 周期切换
          Row() {
            ForEach([7, 30, 90], (item: number) => {
              Text(item.toString() + ' 日')
                .fontSize(13)
                .fontColor(this.days === item ? OrbitTheme.white : OrbitTheme.indigo)
                .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                .backgroundColor(this.days === item ? OrbitTheme.indigo : '#145B6EF5')
                .borderRadius(20)
                .margin({ right: 8 })
                .onClick(() => {
                  this.days = item;
                  this.refresh();
                })
            }, (item: number) => item.toString())
          }
          .width('100%')
          .margin({ bottom: 16 })

          if (this.snapshot.insights) {
            Column() {
              SectionTitle('专注概览')
              GlassCard() {
                this.metricRow('专注时长', Math.floor((this.snapshot.insights?.summary.focusDurationSec ?? 0) / 60).toString() + ' 分钟')
                this.metricRow('完成率', Math.round((this.snapshot.insights?.summary.completionRate ?? 0) * 100).toString() + '%')
                this.metricRow('净扣除光子', (this.snapshot.insights?.summary.netDeductedPhotons ?? 0).toString())
                this.metricRow('连续专注', (this.snapshot.insights?.streakDays ?? 0).toString() + ' 天')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)

            Column() {
              SectionTitle('洞察趋势')
              GlassCard() {
                Text(this.changePct() === undefined
                  ? '上一周期暂无可比数据，继续专注即可生成趋势。'
                  : '较上一周期的专注时长变化 ' + (this.changePct()! >= 0 ? '+' : '') +
                    this.changePct()!.toFixed(0) + '%')
                  .fontSize(14)
                  .fontColor(this.changePct() !== undefined && this.changePct()! >= 0
                    ? OrbitTheme.success : OrbitTheme.subInk)
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ top: 20 })

            Column() {
              SectionTitle('最佳专注时段')
              GlassCard() {
                if (this.bestHours().length === 0) {
                  Text('数据不足，完成几次专注后即可看到高效时段。')
                    .fontSize(14)
                    .fontColor(OrbitTheme.subInk)
                } else {
                  ForEach(this.bestHours(), (h: FocusHourDto) => {
                    Row() {
                      Text(h.hour.toString() + ':00').fontSize(14).fontColor(OrbitTheme.ink).layoutWeight(1)
                      Text(Math.floor(h.focusDurationSec / 60).toString() + ' 分钟')
                        .fontSize(14)
                        .fontColor(OrbitTheme.mint)
                    }
                    .width('100%')
                    .padding({ top: 6, bottom: 6 })
                  }, (h: FocusHourDto) => h.hour.toString())
                  Text('这些时段的累计专注时长最高，适合安排重要任务。')
                    .fontSize(12)
                    .fontColor(OrbitTheme.subInk)
                    .margin({ top: 8 })
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ top: 20 })
          }

          Column() {
            SectionTitle('近 7 日')
            GlassCard() {
              if (this.snapshot.records.length === 0) {
                EmptyView({ text: '暂无每日记录，完成一次专注后这里会出现每天的进展。' })
              } else {
                ForEach(this.snapshot.records, (r: DailyRecordDto) => {
                  Column() {
                    Row() {
                      Text(dayLabel(r.date)).fontSize(14).fontColor(OrbitTheme.ink).layoutWeight(1)
                      Text(Math.floor(r.focusDurationSec / 60).toString() + ' 分钟')
                        .fontSize(14)
                        .fontColor(OrbitTheme.mint)
                    }
                    .width('100%')
                    Text('完成 ' + r.completed.toString() + ' · 保护 ' + r.protected.toString() +
                      ' · 扣除 ' + r.deductedPhotons.toString() + ' 光子')
                      .fontSize(12)
                      .fontColor(OrbitTheme.subInk)
                      .margin({ top: 4 })
                  }
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                }, (r: DailyRecordDto) => r.date)
              }
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 20, bottom: 32 })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  metricRow(label: string, value: string) {
    Row() {
      Text(label).fontSize(14).fontColor(OrbitTheme.subInk).layoutWeight(1)
      Text(value).fontSize(15).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.ink)
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }
}
