import { OrbitViewModel, OrbitSnapshot } from '../../core/storage/OrbitViewModel';
import { OrbitSession } from '../../core/models/OrbitModels';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, PrimaryButton, GhostButton, ScreenHeader, SectionTitle, StatusPill } from '../../ui/components/Components';

/** 账号与安全：手机号登录 / 绑定、实名认证、结算明细 */
@Component
export struct AccountScreen {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  @State phone: string = '';
  @State code: string = '';
  @State name: string = '';
  @State idNumber: string = '';
  @State loginMode: boolean = false;
  onChanged: () => void = () => {};
  onBack: () => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();

  aboutToAppear(): void { this.refresh(); }

  private async refresh(): Promise<void> {
    this.snapshot = this.vm.makeSnapshot();
  }

  private async sendCode(login: boolean): Promise<void> {
    this.loginMode = login;
    await this.vm.requestPhoneCode(this.phone, login);
    this.refresh();
  }

  private async submitCode(): Promise<void> {
    if (this.loginMode) {
      await this.vm.phoneLogin(this.code);
    } else {
      await this.vm.bindPhone(this.code);
    }
    this.refresh();
    this.onChanged();
  }

  private async realName(): Promise<void> {
    await this.vm.verifyRealName(this.name, this.idNumber);
    this.refresh();
    this.onChanged();
  }

  private settledSessions(): OrbitSession[] {
    return this.snapshot.sessions.filter((s) => s.status === 'SETTLED' || s.status === 'EXIT');
  }

  private lastSettled(): OrbitSession | undefined {
    const list = this.settledSessions();
    return list.length > 0 ? list[0] : undefined;
  }

  build() {
    Column() {
      ScreenHeader({ title: '账号与安全', subtitle: '绑定手机号后可用手机号登录', onBack: () => this.onBack() })

      Scroll() {
        Column() {
          Column() {
            SectionTitle('手机号')
            GlassCard() {
              Row() {
                StatusPill({ text: this.snapshot.profile?.phoneBound ? '已绑定' : '尚未绑定手机号' })
              }
              .width('100%')
              if (this.snapshot.profile?.phoneMask) {
                Text(this.snapshot.profile!.phoneMask).fontSize(14).fontColor(OrbitTheme.ink).margin({ top: 10 })
              }
              TextInput({ placeholder: '请输入手机号' })
                .type(InputType.PhoneNumber)
                .height(48)
                .backgroundColor(OrbitTheme.surfaceVariant)
                .borderRadius(OrbitTheme.r14)
                .margin({ top: 14 })
                .onChange((value: string) => { this.phone = value; })
              Row() {
                Column() {
                  GhostButton({ text: '获取登录验证码', action: () => { this.sendCode(true); } })
                }.layoutWeight(1)
                Column() {
                  GhostButton({ text: '获取绑定验证码', action: () => { this.sendCode(false); } })
                }.layoutWeight(1).margin({ left: 10 })
              }
              .width('100%')
              .margin({ top: 10 })

              if (this.snapshot.smsChallenge) {
                Text('联调测试模式').fontSize(13).fontColor(OrbitTheme.amber).margin({ top: 14 })
                if (this.snapshot.smsChallenge!.testCode) {
                  Text('测试验证码：' + this.snapshot.smsChallenge!.testCode)
                    .fontSize(14)
                    .fontColor(OrbitTheme.ink)
                    .margin({ top: 6 })
                }
                TextInput({ placeholder: '请输入验证码' })
                  .type(InputType.Number)
                  .height(48)
                  .backgroundColor(OrbitTheme.surfaceVariant)
                  .borderRadius(OrbitTheme.r14)
                  .margin({ top: 10 })
                  .onChange((value: string) => { this.code = value; })
                Column() {
                  PrimaryButton({ text: '提交验证码', action: () => { this.submitCode(); } })
                }
                  .margin({ top: 10 })
              }
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Column() {
            SectionTitle('实名认证')
            GlassCard() {
              Text('仅在测试环境模拟，不会上传真实证件信息。')
                .fontSize(13)
                .fontColor(OrbitTheme.subInk)
              Text('测试身份：TEST-ADULT（成年） / TEST-MINOR（未成年）')
                .fontSize(13)
                .fontColor(OrbitTheme.subInk)
                .margin({ top: 6 })
              TextInput({ placeholder: '姓名' })
                .height(48)
                .backgroundColor(OrbitTheme.surfaceVariant)
                .borderRadius(OrbitTheme.r14)
                .margin({ top: 12 })
                .onChange((value: string) => { this.name = value; })
              TextInput({ placeholder: '证件号（测试用 TEST-ADULT / TEST-MINOR）' })
                .height(48)
                .backgroundColor(OrbitTheme.surfaceVariant)
                .borderRadius(OrbitTheme.r14)
                .margin({ top: 10 })
                .onChange((value: string) => { this.idNumber = value; })
              Column() {
                PrimaryButton({ text: '提交认证', action: () => { this.realName(); } })
              }
                .margin({ top: 12 })
              Text('当前状态：' + (this.snapshot.profile?.realName.status ?? 'unverified'))
                .fontSize(13)
                .fontColor(OrbitTheme.subInk)
                .margin({ top: 10 })
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 20 })

          Column() {
            SectionTitle('本次结算')
            GlassCard() {
              if (!this.lastSettled()) {
                Text('暂无结算记录').fontSize(14).fontColor(OrbitTheme.subInk)
              } else {
                Text('结算前 ' + (this.lastSettled()!.result?.before?.available ?? 0).toString() +
                  ' · 结算后 ' + (this.lastSettled()!.result?.after?.available ?? 0).toString())
                  .fontSize(14)
                  .fontColor(OrbitTheme.ink)
                Text('扣除 ' + (this.lastSettled()!.result?.deducted ?? 0).toString() +
                  ' · 返还 ' + (this.lastSettled()!.result?.released ?? 0).toString() +
                  ' · 奖励 ' + (this.lastSettled()!.result?.rewarded ?? 0).toString())
                  .fontSize(13)
                  .fontColor(OrbitTheme.subInk)
                  .margin({ top: 6 })
                if (this.lastSettled()!.protectionReason) {
                  Text('保护原因：' + this.lastSettled()!.protectionReason)
                    .fontSize(13)
                    .fontColor(OrbitTheme.mint)
                    .margin({ top: 6 })
                }
              }
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 20 })

          Column() {
            SectionTitle('订阅说明')
            GlassCard() {
              Text('Android 版通过 Google Play 订阅；鸿蒙版订阅能力即将开放，当前保留免费版功能。')
                .fontSize(14)
                .fontColor(OrbitTheme.subInk)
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
}
