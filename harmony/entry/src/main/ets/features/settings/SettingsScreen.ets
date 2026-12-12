import { OrbitViewModel, OrbitSnapshot } from '../../core/storage/OrbitViewModel';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, GhostButton, PrimaryButton, ScreenHeader, SectionTitle } from '../../ui/components/Components';

/** 我的：账户概览、账号与安全、会员订阅、注销、版本说明 */
@Component
export struct SettingsScreen {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  @State showDeleteDialog: boolean = false;
  onAccount: () => void = () => {};
  onSubscription: () => void = () => {};
  onChanged: () => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();

  aboutToAppear(): void { this.refresh(); }

  private async refresh(): Promise<void> {
    await this.vm.refresh();
    this.snapshot = this.vm.makeSnapshot();
  }

  private planText(): string {
    return this.snapshot.subscription?.active ? 'Orbit Pro' : '免费版';
  }

  private userIdMask(): string {
    const id = this.snapshot.profile?.userId ?? '';
    return id.length > 8 ? id.substring(0, 8) + '…' : id;
  }

  private realNameText(): string {
    const status = this.snapshot.profile?.realName.status ?? 'unverified';
    if (status === 'verified') { return '已实名'; }
    if (status === 'pending' || status === 'reviewing') { return '审核中'; }
    if (status === 'failed' || status === 'rejected') { return '未通过'; }
    return '未实名';
  }

  build() {
    Stack() {
      Column() {
        ScreenHeader({ title: '我的', subtitle: '知止 Orbit · 懂停止，才走得远' })

        Scroll() {
          Column() {
            GlassCard() {
              Text('账户').fontSize(16).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.ink)
              Text('ID ' + this.userIdMask()).fontSize(13).fontColor(OrbitTheme.subInk).margin({ top: 8 })
              Text((this.snapshot.profile?.accountType ?? 'anon') === 'anon' ? '匿名账户' : '手机号账户')
                .fontSize(13)
                .fontColor(OrbitTheme.subInk)
                .margin({ top: 4 })
              Text('当前套餐：' + this.planText()).fontSize(13).fontColor(OrbitTheme.subInk).margin({ top: 4 })
              Text('实名状态：' + this.realNameText()).fontSize(13).fontColor(OrbitTheme.subInk).margin({ top: 4 })
            }

            Column() {
              SectionTitle('账户与安全')
              GlassCard() {
                this.menuRow('账号与安全', () => this.onAccount())
                this.menuRow('会员订阅', () => this.onSubscription())
                this.menuRow('关于与隐私', () => {})
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ top: 20 })

            Column() {
              GhostButton({ text: '注销账户', action: () => { this.showDeleteDialog = true; } })
            }
              .margin({ top: 24 })

            Text('版本 v1.0.2 · 数据仅在本机与匿名账户间同步，不收集通讯录、位置与应用内容，仅记录你主动选择的专注意图。')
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

      // 不透明弹窗容器：白底 + 圆角 + padding + maxHeight，避免背景文字透出与输入法遮挡
      if (this.showDeleteDialog) {
        Column() {
          Column()
            .width('100%')
            .layoutWeight(1)
            .backgroundColor('#66000000')
            .onClick(() => { this.showDeleteDialog = false; })

          Scroll() {
            Column() {
              Text('注销账户').fontSize(18).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.ink)
              Text('将清除本机的登录凭证、专注会话与应用规则，且不可恢复。')
                .fontSize(14)
                .fontColor(OrbitTheme.subInk)
                .margin({ top: 12 })
              Text('注销后账户内光子与记录将无法找回，请确认继续。')
                .fontSize(14)
                .fontColor(OrbitTheme.error)
                .margin({ top: 8 })
              Column() {
                PrimaryButton({ text: '确认注销', action: () => { this.deleteAccount(); } })
              }
                .margin({ top: 20 })
              Column() {
                GhostButton({ text: '取消', action: () => { this.showDeleteDialog = false; } })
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
  menuRow(title: string, action: () => void) {
    Row() {
      Text(title).fontSize(15).fontColor(OrbitTheme.ink).layoutWeight(1)
      Text('>').fontSize(15).fontColor(OrbitTheme.subInk)
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .onClick(() => action())
  }

  private async deleteAccount(): Promise<void> {
    this.showDeleteDialog = false;
    await this.vm.deleteAccount();
    this.onChanged();
  }
}
