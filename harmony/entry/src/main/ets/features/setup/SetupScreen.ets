import { OrbitViewModel, OrbitSnapshot } from '../../core/storage/OrbitViewModel';
import { RuleConfigDto, AppRule } from '../../core/models/OrbitModels';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, PrimaryButton, GhostButton, ScreenHeader, SectionTitle, StatusPill } from '../../ui/components/Components';

/** 开启专注：两步（配置 + 规则确认），计时模式不读取真实应用清单 */
@Component
export struct SetupScreen {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  @State step: number = 0;
  @State mode: string = 'light';
  @State durationMin: number = 30;
  @State intentLabel: string = '';
  @State title: string = '';
  @State agreed: boolean = false;
  @State deductionSwitch: boolean = false;
  onChanged: () => void = () => {};
  onStart: () => void = () => {};
  onBack: () => void = () => {};
  onRecharge: () => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();

  aboutToAppear(): void {
    this.snapshot = this.vm.makeSnapshot();
    this.durationMin = this.recommendedMinutes();
  }

  private config(): RuleConfigDto | undefined { return this.snapshot.rule?.config; }
  private ruleVersion(): string { return this.snapshot.rule?.ruleVersion ?? ''; }

  private photonsPerMinute(): number {
    return Math.max(1, this.config()?.photonsPerMinute ?? 10);
  }

  private hold(): number {
    // 100 光子 / 10 分钟 = 10 光子 / 分钟，按所选时长线性预扣。
    return this.durationMin * this.photonsPerMinute();
  }

  private recommendedMinutes(): number {
    const exp = this.snapshot.experiments['focus_onboarding'];
    if (!exp) { return 30; }
    const v = exp.params['recommendedMinutes'];
    return typeof v === 'number' ? v as number : 30;
  }

  private rules(): AppRule[] { return this.snapshot.appRules; }

  private async addIntent(): Promise<void> {
    if (this.intentLabel.trim() === '') { return; }
    await this.vm.addRule(this.intentLabel.trim(), false);
    this.intentLabel = '';
    this.snapshot = this.vm.makeSnapshot();
  }

  private async removeIntent(packageName: string): Promise<void> {
    await this.vm.removeRule(packageName);
    this.snapshot = this.vm.makeSnapshot();
  }

  private async start(): Promise<void> {
    const labels = this.rules().map((r) => r.label).join('、');
    const ok = await this.vm.startSession(this.mode, this.durationMin, this.hold(),
      this.title.trim() === '' ? labels : this.title.trim());
    this.snapshot = this.vm.makeSnapshot();
    if (ok) {
      this.onChanged();
      this.onStart();
    }
  }

  build() {
    Column() {
      ScreenHeader({
        title: this.step === 0 ? '开启专注' : '确认规则',
        subtitle: this.step === 0 ? '配置模式、时长与专注意图' : '规则版本 ' + this.ruleVersion(),
        onBack: () => {
          if (this.step === 1) { this.step = 0; } else { this.onBack(); }
        }
      })

      Scroll() {
        Column() {
          Row() {
            StatusPill({ text: this.step === 0 ? '① 配置' : '② 规则确认' })
          }
          .width('100%')
          .margin({ bottom: 16 })

          if (this.step === 0) {
            this.configStep()
          } else {
            this.ruleStep()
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
  }

  @Builder
  configStep() {
    Column() {
      SectionTitle('模式')
      GlassCard() {
        Row() {
          Text('轻度自控')
            .fontSize(15)
            .fontColor(this.mode === 'light' ? OrbitTheme.indigo : OrbitTheme.subInk)
            .layoutWeight(1)
          Text(this.mode === 'light' ? '✓' : '○').fontColor(OrbitTheme.indigo)
        }
        .width('100%')
        .padding({ top: 10, bottom: 10 })
        .onClick(() => {
          this.mode = 'light';
          this.durationMin = (this.config()?.modes['light']?.durationSec ?? 1800) / 60;
        })
        Row() {
          Text('中度自控')
            .fontSize(15)
            .fontColor(this.mode === 'medium' ? OrbitTheme.indigo : OrbitTheme.subInk)
            .layoutWeight(1)
          Text(this.mode === 'medium' ? '✓' : '○').fontColor(OrbitTheme.indigo)
        }
        .width('100%')
        .padding({ top: 10, bottom: 10 })
        .onClick(() => {
          this.mode = 'medium';
          this.durationMin = (this.config()?.modes['medium']?.durationSec ?? 3600) / 60;
        })
      }

      Column() {
        SectionTitle('时长')
        GlassCard() {
          Row() {
            ForEach([15, 30, 60, 90], (m: number) => {
              Text(m.toString() + ' 分钟')
                .fontSize(13)
                .fontColor(this.durationMin === m ? OrbitTheme.white : OrbitTheme.indigo)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .backgroundColor(this.durationMin === m ? OrbitTheme.indigo : '#145B6EF5')
                .borderRadius(20)
                .margin({ right: 8 })
                .onClick(() => { this.durationMin = m; })
            }, (m: number) => m.toString())
          }
          .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: 20 })

      Column() {
        GlassCard() {
          Text('本次预扣 ' + this.hold().toString() + ' 光子（' + this.photonsPerMinute().toString() +
            ' 光子/分钟，100 光子/10 分钟）；当前可用 ' +
            (this.snapshot.account?.available ?? 0).toString() + ' 光子。')
            .fontSize(13)
            .fontColor(OrbitTheme.subInk)
          if ((this.snapshot.account?.available ?? 0) < this.hold()) {
            Text('光子不足，还差 ' + (this.hold() - (this.snapshot.account?.available ?? 0)).toString() +
              ' 光子，请先充值。')
              .fontSize(13)
              .fontColor(OrbitTheme.error)
              .margin({ top: 6 })
            Text('去充值')
              .fontSize(14)
              .fontColor(OrbitTheme.indigo)
              .margin({ top: 8 })
              .onClick(() => { this.onRecharge(); })
          }
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: 20 })

      Column() {
        SectionTitle('专注意图')
        GlassCard() {
          Text('写下这段时间想完成的事，作为本次专注的意图标签。')
            .fontSize(13)
            .fontColor(OrbitTheme.subInk)
          Row() {
            TextInput({ placeholder: '例如：写完方案初稿' })
              .height(48)
              .backgroundColor(OrbitTheme.surfaceVariant)
              .borderRadius(OrbitTheme.r14)
              .layoutWeight(1)
              .onChange((v: string) => { this.intentLabel = v; })
            Text('添加')
              .fontSize(14)
              .fontColor(OrbitTheme.indigo)
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })
              .onClick(() => { this.addIntent(); })
          }
          .width('100%')
          .margin({ top: 12 })

          ForEach(this.rules(), (r: AppRule) => {
            Row() {
              Text(r.label).fontSize(14).fontColor(OrbitTheme.ink).layoutWeight(1)
              Text('×').fontSize(16).fontColor(OrbitTheme.error)
                .onClick(() => { this.removeIntent(r.packageName); })
            }
            .width('100%')
            .padding({ top: 8, bottom: 8 })
          }, (r: AppRule) => r.packageName)

          TextInput({ placeholder: '本次标题（可选）' })
            .height(48)
            .backgroundColor(OrbitTheme.surfaceVariant)
            .borderRadius(OrbitTheme.r14)
            .margin({ top: 12 })
            .onChange((v: string) => { this.title = v; })

          Text('iOS / 鸿蒙版采用计时模式，专注期间以倒计时为准，不读取其他应用。')
            .fontSize(12)
            .fontColor(OrbitTheme.subInk)
            .margin({ top: 12 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: 20 })

      if (this.rules().length === 0) {
        Text('至少添加一个意图标签后再开始。')
          .fontSize(13)
          .fontColor(OrbitTheme.error)
          .margin({ top: 16 })
      }

      Column() {
        PrimaryButton({
          text: '下一步：确认规则',
          isEnabled: this.rules().length > 0,
          action: () => { this.step = 1; }
        })
      }
      .margin({ top: 24 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  ruleStep() {
    Column() {
      SectionTitle('本次规则')
      GlassCard() {
        this.ruleLine('模式与时长',
          (this.mode === 'light' ? '轻度自控' : '中度自控') + ' · ' + this.durationMin.toString() + ' 分钟')
        this.ruleLine('封存光子', this.hold().toString() + ' 光子（' + this.photonsPerMinute().toString() +
          ' 光子/分钟，启动时从可用余额预扣）')
        this.ruleLine('单次上限', Math.floor(this.hold() * (this.config()?.capOncePct ?? 0.15)).toString() + ' 光子')
        this.ruleLine('每日上限', Math.floor(this.hold() * (this.config()?.capDailyPct ?? 0.5)).toString() + ' 光子')
        this.ruleLine('提前结束扣除',
          (this.config()?.exitDeductionEnabled ?? false)
            ? Math.floor(this.hold() * (this.config()?.exitDeductPct ?? 0.15)).toString() + ' 光子'
            : '当前规则未开启')
        Text('扣减合计不会超过本次封存额度；鸿蒙计时模式以倒计时完成为准。')
          .fontSize(13)
          .fontColor(OrbitTheme.subInk)
          .margin({ top: 12 })
      }

      Column() {
        SectionTitle('违规扣除')
        GlassCard() {
          Row() {
            Text('计时模式下不读取其他应用使用记录；该开关仅作规则说明，结算以倒计时完成为准。')
              .fontSize(13)
              .fontColor(OrbitTheme.subInk)
              .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.deductionSwitch })
              .selectedColor(OrbitTheme.indigo)
              .onChange((v: boolean) => { this.deductionSwitch = v; })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: 20 })

      Row() {
        Toggle({ type: ToggleType.Checkbox, isOn: this.agreed })
          .selectedColor(OrbitTheme.indigo)
          .onChange((v: boolean) => { this.agreed = v; })
        Text('我已了解封存、扣除、上限、保护与申诉规则')
          .fontSize(13)
          .fontColor(OrbitTheme.ink)
          .layoutWeight(1)
          .margin({ left: 8 })
      }
      .width('100%')
      .margin({ top: 20 })

      Column() {
        PrimaryButton({ text: '开始专注', isEnabled: this.agreed, action: () => { this.start(); } })
      }
        .margin({ top: 20 })
      Column() {
        GhostButton({ text: '返回修改', action: () => { this.step = 0; } })
      }
        .margin({ top: 10 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  ruleLine(label: string, value: string) {
    Row() {
      Text(label).fontSize(14).fontColor(OrbitTheme.subInk).layoutWeight(1)
      Text(value).fontSize(14).fontColor(OrbitTheme.ink)
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }
}
