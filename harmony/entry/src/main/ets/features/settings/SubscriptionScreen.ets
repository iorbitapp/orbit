import { OrbitViewModel, OrbitSnapshot } from '../../core/storage/OrbitViewModel';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, GhostButton, ScreenHeader, SectionTitle, StatusPill } from '../../ui/components/Components';

/** 会员订阅：第一阶段只查询状态与展示 Pro 权益，不伪造购买成功 */
@Component
export struct SubscriptionScreen {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  onBack: () => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();

  aboutToAppear(): void {
    this.snapshot = this.vm.makeSnapshot();
  }

  build() {
    Column() {
      ScreenHeader({ title: '会员订阅', onBack: () => this.onBack() })

      Scroll() {
        Column() {
          GlassCard() {
            Row() {
              Text('当前方案：' + (this.snapshot.subscription?.plan ?? 'free'))
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(OrbitTheme.ink)
                .layoutWeight(1)
              StatusPill({ text: this.snapshot.subscription?.active ? 'Orbit Pro 已激活' : '免费版' })
            }
            .width('100%')
            if (this.snapshot.subscription?.expiresAt) {
              Text('有效期至：' + this.snapshot.subscription!.expiresAt)
                .fontSize(13)
                .fontColor(OrbitTheme.subInk)
                .margin({ top: 10 })
            }
          }

          Column() {
            SectionTitle('Pro 权益')
            GlassCard() {
              Text('· 90 天统计与洞察解锁').fontSize(14).fontColor(OrbitTheme.ink)
              Text('· 更长周期的趋势对比').fontSize(14).fontColor(OrbitTheme.ink).margin({ top: 8 })
              Text('· 优先客服与申诉通道').fontSize(14).fontColor(OrbitTheme.ink).margin({ top: 8 })
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 20 })

          Column() {
            GlassCard() {
              Text('鸿蒙版即将开放').fontSize(15).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.amber)
              Text('Google Play 订阅不适用于鸿蒙版。第二阶段将接入华为 IAP Kit，并在服务端增加鸿蒙订单验签后开放购买；当前不复用 Google Play 的 verify 路径。')
                .fontSize(14)
                .fontColor(OrbitTheme.subInk)
                .margin({ top: 8 })
            }
          }
          .margin({ top: 20 })

          Column() {
            GhostButton({ text: '返回', action: () => this.onBack() })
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
  }
}
