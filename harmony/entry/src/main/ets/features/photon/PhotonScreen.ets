import { OrbitViewModel, OrbitSnapshot } from '../../core/storage/OrbitViewModel';
import { LedgerItemDto } from '../../core/models/OrbitModels';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, PrimaryButton, ScreenHeader, EmptyView, SectionTitle, StatusPill } from '../../ui/components/Components';
import { shortTime } from '../../core/util/Time';

/** 光子：账户概览、近期流水、充值入口 */
@Component
export struct PhotonScreen {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  onRecharge: () => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();

  aboutToAppear(): void { this.refresh(); }

  private async refresh(): Promise<void> {
    await this.vm.refreshAccount();
    this.snapshot = this.vm.makeSnapshot();
  }

  private ledgerLabel(type: string): string {
    if (type === 'REWARD_CREDIT') { return '奖励入账'; }
    if (type === 'TOPUP') { return '充值到账'; }
    if (type === 'SESSION_HOLD') { return '专注封存'; }
    if (type === 'SESSION_RETURN') { return '封存返还'; }
    if (type === 'DEDUCTION') { return '违规扣除'; }
    return type;
  }

  build() {
    Column() {
      ScreenHeader({ title: '光子', subtitle: '每一次克制都在积累' })

      Scroll() {
        Column() {
          GlassCard() {
            Row() {
              Text('光子账户').fontSize(16).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.ink)
              Blank()
              StatusPill({ text: this.snapshot.online ? '已同步' : '离线' })
            }
            .width('100%')

            Row() {
              this.statBlock('可用光子', (this.snapshot.account?.available ?? 0).toString(), OrbitTheme.indigo)
              this.statBlock('累计获得', (this.snapshot.account?.totalEarned ?? 0).toString(), OrbitTheme.mint)
              this.statBlock('累计扣除', (this.snapshot.account?.totalDeducted ?? 0).toString(), OrbitTheme.amber)
            }
            .width('100%')
            .margin({ top: 18 })
            .justifyContent(FlexAlign.SpaceBetween)
          }

          Column() {
            SectionTitle('近期流水')
            GlassCard() {
              if (this.snapshot.ledger.length === 0) {
                EmptyView({ text: '暂无流水记录。完成专注或充值后，光子变动会记录在这里。' })
              } else {
                ForEach(this.snapshot.ledger.slice(0, 20), (item: LedgerItemDto) => {
                  Row() {
                    Column() {
                      Text(this.ledgerLabel(item.type)).fontSize(14).fontColor(OrbitTheme.ink)
                      Text(shortTime(item.createdAt)).fontSize(12).fontColor(OrbitTheme.subInk).margin({ top: 3 })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    Text((item.amount >= 0 ? '+' : '') + item.amount.toString())
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(item.amount >= 0 ? OrbitTheme.success : OrbitTheme.error)
                  }
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                }, (item: LedgerItemDto) => item.ledgerId)
              }
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 20 })

          Column() {
            PrimaryButton({ text: '充值光子', action: () => this.onRecharge() })
          }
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
  statBlock(label: string, value: string, color: string) {
    Column() {
      Text(label).fontSize(12).fontColor(OrbitTheme.subInk)
      Text(value).fontSize(20).fontWeight(FontWeight.Medium).fontColor(color).margin({ top: 6 })
    }
    .alignItems(HorizontalAlign.Start)
  }
}
