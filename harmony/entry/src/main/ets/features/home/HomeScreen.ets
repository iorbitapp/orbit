import { OrbitViewModel, OrbitSnapshot } from '../../core/storage/OrbitViewModel';
import { SessionResultDto } from '../../core/models/OrbitModels';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, PrimaryButton, ScreenHeader, StatusPill, SectionTitle } from '../../ui/components/Components';

/** 今日：连接状态、光子余额、今日统计、开启专注、今日建议 */
@Component
export struct HomeScreen {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  onStartFocus: () => void = () => {};
  onOpenFocus: () => void = () => {};
  onViewRecords: () => void = () => {};
  onOpenRelax: () => void = () => {};
  onShowResult: (result: SessionResultDto) => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();

  aboutToAppear(): void { this.refresh(); }

  private async refresh(): Promise<void> {
    await this.vm.refreshAccount();
    this.snapshot = this.vm.makeSnapshot();
  }

  private todayMinutes(): number {
    let total = 0;
    for (const r of this.snapshot.records) {
      if (this.isToday(r.date)) { total += Math.floor(r.focusDurationSec / 60); }
    }
    return total;
  }

  private todayDeducted(): number {
    let total = 0;
    for (const r of this.snapshot.records) {
      if (this.isToday(r.date)) { total += r.deductedPhotons; }
    }
    return total;
  }

  private isToday(date: string): boolean {
    const d = new Date();
    const y = d.getFullYear().toString();
    const m = d.getMonth() + 1 < 10 ? '0' + (d.getMonth() + 1).toString() : (d.getMonth() + 1).toString();
    const day = d.getDate() < 10 ? '0' + d.getDate().toString() : d.getDate().toString();
    return date === y + '-' + m + '-' + day;
  }

  private advice(): string {
    const summary = this.snapshot.insights?.summary;
    if (!summary) {
      return '还没有专注记录。先完成一次 15 分钟的小目标，让今天有个好的开始。';
    }
    if (summary.completionRate < 0.5 && summary.totalSessions > 0) {
      return '最近完成率只有 ' + Math.round(summary.completionRate * 100).toString() +
        '%。先完成一次 15 分钟的小目标，把节奏找回来。';
    }
    const hours = this.snapshot.insights?.bestFocusHours ?? [];
    if (hours.length > 0) {
      return '你通常在 ' + hours[0].hour.toString() + ' 前后更专注，把重要任务安排在这个时段吧。';
    }
    return '保持节奏，每一次克制都在积累光子。';
  }

  build() {
    Column() {
      ScreenHeader({ title: '今日', subtitle: '懂停止，才走得远' })

      Scroll() {
        Column() {
          Row() {
            StatusPill({ text: this.snapshot.online ? '已连接' : '离线', color: this.snapshot.online ? OrbitTheme.success : OrbitTheme.error })
            Blank()
            Text('可用光子 ' + (this.snapshot.account?.available ?? 0).toString())
              .fontSize(13)
              .fontColor(OrbitTheme.subInk)
          }
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 12 })

          GlassCard() {
            Text('光子账户')
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(OrbitTheme.ink)
            Row() {
              this.statBlock('可用光子', (this.snapshot.account?.available ?? 0).toString(), OrbitTheme.indigo)
              this.statBlock('今日专注', this.todayMinutes().toString() + ' 分钟', OrbitTheme.mint)
              this.statBlock('今日扣除', this.todayDeducted().toString(), OrbitTheme.amber)
            }
            .width('100%')
            .margin({ top: 16 })
            .justifyContent(FlexAlign.SpaceBetween)
          }

          Column() {
            PrimaryButton({
              text: this.snapshot.activeSession ? '继续专注' : '开启专注',
              action: () => {
                if (this.snapshot.activeSession) { this.onOpenFocus(); } else { this.onStartFocus(); }
              }
            })
          }
          .margin({ top: 20 })

          Column() {
            GlassCard() {
              Row() {
                Text('呼吸放松 · 4-7-8 / 箱式呼吸 · 自然白噪声')
                  .fontSize(13)
                  .fontColor(OrbitTheme.ink)
                  .layoutWeight(1);
                Text('>')
                  .fontSize(16)
                  .fontColor(OrbitTheme.subInk);
              }
              .width('100%')
              .onClick(() => { this.onOpenRelax(); })
            }
          }
          .width('100%')
          .margin({ top: 12 })

          Column() {
            SectionTitle('今日建议')
            GlassCard() {
              Text(this.advice())
                .fontSize(14)
                .fontColor(OrbitTheme.subInk)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 24 })

          Text('查看近 7 日记录 >')
            .fontSize(14)
            .fontColor(OrbitTheme.indigo)
            .margin({ top: 20 })
            .onClick(() => this.onViewRecords())

          Text('鸿蒙版采用计时模式：专注期间以倒计时为准，不读取其他应用。')
            .fontSize(12)
            .fontColor(OrbitTheme.subInk)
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
  }

  @Builder
  statBlock(label: string, value: string, color: string) {
    Column() {
      Text(label).fontSize(12).fontColor(OrbitTheme.subInk)
      Text(value).fontSize(18).fontWeight(FontWeight.Medium).fontColor(color).margin({ top: 6 })
    }
    .alignItems(HorizontalAlign.Start)
  }
}
