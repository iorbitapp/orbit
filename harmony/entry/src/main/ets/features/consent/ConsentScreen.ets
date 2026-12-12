import { OrbitViewModel } from '../../core/storage/OrbitViewModel';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, PrimaryButton, OrbitBackground } from '../../ui/components/Components';

/** 首次隐私政策 + 成年人确认（对齐 Android 启动同意页 / iOS ConsentScreen） */
@Component
export struct ConsentScreen {
  @State agreed: boolean = false;
  @State adult: boolean = false;
  @State busy: boolean = false;
  onReady: () => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();

  build() {
    OrbitBackground() {
      Scroll() {
        Column() {
          Text('知止 Orbit')
            .fontSize(32)
            .fontWeight(FontWeight.Lighter)
            .fontColor(OrbitTheme.ink)
            .margin({ top: 40 })
          Text('懂停止，才走得远')
            .fontSize(14)
            .fontColor(OrbitTheme.subInk)
            .margin({ top: 6, bottom: 24 })

          GlassCard() {
            Text('使用前，请确认你的数据边界')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(OrbitTheme.ink)
            Text('专注功能会在你授权后记录计时与任务数据，鸿蒙版采用计时模式，不会读取你其他应用的使用记录、消息或内容。手机号绑定与实名认证是独立可选功能，需分别授权。')
              .fontSize(14)
              .fontColor(OrbitTheme.subInk)
              .margin({ top: 10 })
          }

          Column() {
            Row() {
              Toggle({ type: ToggleType.Switch, isOn: this.agreed })
                .selectedColor(OrbitTheme.indigo)
                .onChange((value: boolean) => { this.agreed = value; })
              Text('我已阅读并同意《隐私政策》（consent-v1），了解账户、任务与事件数据的用途')
                .fontSize(13)
                .fontColor(OrbitTheme.ink)
                .layoutWeight(1)
                .margin({ left: 10 })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row() {
              Toggle({ type: ToggleType.Switch, isOn: this.adult })
                .selectedColor(OrbitTheme.indigo)
                .onChange((value: boolean) => { this.adult = value; })
              Text('我确认已年满 18 周岁；实名结果为未成年人时将停止惩罚性任务')
                .fontSize(13)
                .fontColor(OrbitTheme.ink)
                .layoutWeight(1)
                .margin({ left: 10 })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .margin({ top: 14 })
          }
          .width('100%')
          .padding({ left: 4, right: 4, top: 20, bottom: 20 })

          PrimaryButton({
            text: this.busy ? '创建中…' : '同意并开始',
            isEnabled: this.agreed && this.adult && !this.busy,
            action: () => { this.start(); }
          })
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 40 })
      }
      .width('100%')
      .height('100%')
    }
  }

  private async start(): Promise<void> {
    this.busy = true;
    await this.vm.createAnonymousAccount();
    this.busy = false;
    this.onReady();
  }
}
