import { OrbitViewModel, OrbitSnapshot } from '../../core/storage/OrbitViewModel';
import { SessionResultDto, OrbitSession } from '../../core/models/OrbitModels';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, PrimaryButton, GhostButton, ScreenHeader, StatusPill } from '../../ui/components/Components';
import { formatRemaining } from '../../core/util/Time';

/** 专注中：绝对时间倒计时、到点结算、提前结束、主动保护 */
@Component
export struct FocusScreen {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  @State tick: number = Date.now();
  @State showExitDialog: boolean = false;
  @State showProtectDialog: boolean = false;
  @State protectReason: string = '';
  onChanged: () => void = () => {};
  onBack: () => void = () => {};
  onFinished: () => void = () => {};
  onShowResult: (result: SessionResultDto) => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();
  private timer: number = -1;
  private settling: boolean = false;

  aboutToAppear(): void {
    this.snapshot = this.vm.makeSnapshot();
    this.timer = setInterval(() => {
      this.tick = Date.now();
      const s = this.active();
      if (s && this.tick >= s.plannedEndAt && !this.settling) {
        this.settle(false);
      }
    }, 1000);
  }

  aboutToDisappear(): void {
    if (this.timer >= 0) { clearInterval(this.timer); }
  }

  private active(): OrbitSession | undefined { return this.snapshot.activeSession; }

  private remaining(): string {
    const s = this.active();
    return formatRemaining(s ? s.plannedEndAt - this.tick : 0);
  }

  private async settle(exitRequested: boolean): Promise<void> {
    if (this.settling) { return; }
    this.settling = true;
    const result = await this.vm.settleActive(exitRequested);
    this.snapshot = this.vm.makeSnapshot();
    this.showExitDialog = false;
    this.settling = false;
    this.onChanged();
    if (result) {
      this.onShowResult(result);
    } else {
      this.onFinished();
    }
  }

  private async protect(): Promise<void> {
    if (this.protectReason.trim() === '') { return; }
    const ok = await this.vm.protectActive(this.protectReason.trim());
    this.showProtectDialog = false;
    this.snapshot = this.vm.makeSnapshot();
    if (ok) {
      this.onChanged();
      this.onFinished();
    }
  }

  build() {
    Stack() {
      Column() {
        ScreenHeader({ title: '专注中', subtitle: '计时模式 · 以倒计时完成为准', onBack: () => this.onBack() })

        Scroll() {
          Column() {
            if (!this.active()) {
              GlassCard() {
                Text('当前没有进行中的任务').fontSize(15).fontColor(OrbitTheme.ink)
              }
              GhostButton({ text: '返回', action: () => this.onFinished() }).margin({ top: 16 })
            } else {
              Column() {
                StatusPill({ text: '计时中' })
                Text(this.remaining())
                  .fontSize(52)
                  .fontWeight(FontWeight.Lighter)
                  .fontColor(OrbitTheme.indigo)
                  .margin({ top: 24 })
                Text('息屏/锁屏不会影响计时。')
                  .fontSize(13)
                  .fontColor(OrbitTheme.subInk)
                  .margin({ top: 10 })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Center)
              .margin({ top: 30 })

              Column() {
                GlassCard() {
                  Row() {
                    Text('已封存').fontSize(14).fontColor(OrbitTheme.subInk).layoutWeight(1)
                    Text(this.active()!.holdAmount.toString() + ' 光子')
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(OrbitTheme.indigo)
                  }
                  .width('100%')
                  Text(this.active()!.title ?? '本次专注')
                    .fontSize(13)
                    .fontColor(OrbitTheme.subInk)
                    .margin({ top: 10 })
                  Text('本模式不读取应用使用记录，完成以倒计时为准。')
                    .fontSize(12)
                    .fontColor(OrbitTheme.subInk)
                    .margin({ top: 10 })
                }
              }
              .margin({ top: 30 })

              Column() {
                GhostButton({ text: '提前结束', action: () => { this.showExitDialog = true; } })
              }
                .margin({ top: 24 })
              Text('无法继续 / 系统异常？申请保护')
                .fontSize(14)
                .fontColor(OrbitTheme.mint)
                .margin({ top: 20 })
                .onClick(() => { this.showProtectDialog = true; })
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 32 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')

      if (this.showExitDialog || this.showProtectDialog) {
        Column() {
          Column()
            .width('100%')
            .layoutWeight(1)
            .backgroundColor('#66000000')
            .onClick(() => {
              this.showExitDialog = false;
              this.showProtectDialog = false;
            })

          Scroll() {
            Column() {
              Text(this.showProtectDialog ? '申请保护' : '提前结束')
                .fontSize(18)
                .fontWeight(FontWeight.Medium)
                .fontColor(OrbitTheme.ink)
              Text(this.showProtectDialog
                ? '如设备异常、系统故障导致无法继续，请说明原因，保护结算不按违规处理。'
                : '提前结束将立即结算：本次封存 ' + (this.active()?.holdAmount ?? 0).toString() +
                  ' 光子，未扣除部分按规则返还；是否额外扣除以当前规则为准。计时模式下没有应用事件扣除。')
                .fontSize(14)
                .fontColor(OrbitTheme.subInk)
                .margin({ top: 12 })
              if (this.showProtectDialog) {
                TextInput({ placeholder: '请说明保护原因' })
                  .height(48)
                  .backgroundColor(OrbitTheme.surfaceVariant)
                  .borderRadius(OrbitTheme.r14)
                  .margin({ top: 14 })
                  .onChange((v: string) => { this.protectReason = v; })
              }
              Column() {
                PrimaryButton({
                  text: this.showProtectDialog ? '提交保护' : '确认提前结束',
                  action: () => {
                    if (this.showProtectDialog) { this.protect(); } else { this.settle(true); }
                  }
                })
              }
              .margin({ top: 20 })
              Column() {
                GhostButton({
                  text: '继续专注',
                  action: () => {
                    this.showExitDialog = false;
                    this.showProtectDialog = false;
                  }
                })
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
}
