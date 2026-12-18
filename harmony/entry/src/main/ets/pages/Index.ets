import { OrbitViewModel, OrbitSnapshot } from '../core/storage/OrbitViewModel';
import { SessionResultDto } from '../core/models/OrbitModels';
import { LoadingView, ToastView, OrbitBackground } from '../ui/components/Components';
import { LiquidGlassTabBar, DEFAULT_TABS, TabItem } from '../ui/components/LiquidGlassTabBar';
import { OrbitTheme } from '../ui/theme/OrbitTheme';
import { ConsentScreen } from '../features/consent/ConsentScreen';
import { HomeScreen } from '../features/home/HomeScreen';
import { RecordsScreen } from '../features/records/RecordsScreen';
import { RelaxScreen } from '../features/relax/RelaxScreen';
import { PhotonScreen } from '../features/photon/PhotonScreen';
import { SettingsScreen } from '../features/settings/SettingsScreen';
import { SetupScreen } from '../features/setup/SetupScreen';
import { FocusScreen } from '../features/focus/FocusScreen';
import { ResultScreen } from '../features/result/ResultScreen';
import { RechargeScreen } from '../features/photon/RechargeScreen';
import { AccountScreen } from '../features/settings/AccountScreen';
import { SubscriptionScreen } from '../features/settings/SubscriptionScreen';
import { PaymentReturn } from '../features/payment/PaymentReturn';

/** NavPathStack 的 param 不能传无类型对象字面量 */
class EmptyParam {
}

class PaymentParam {
  uri: string = '';
}

@Entry
@Component
struct Index {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  @State tab: string = 'home';
  @State wide: boolean = false;
  @Provide('orbitStack') stack: NavPathStack = new NavPathStack();
  @StorageLink('orbit_payment_return') @Watch('onPaymentReturn') paymentReturn: string = '';

  private vm: OrbitViewModel = OrbitViewModel.shared();

  aboutToAppear(): void {
    this.load();
  }

  private async load(): Promise<void> {
    await this.vm.refresh();
    await this.vm.recoverSession();
    this.snapshot = this.vm.makeSnapshot();
  }

  private async reload(): Promise<void> {
    this.snapshot = this.vm.makeSnapshot();
  }

  onPaymentReturn(): void {
    if (this.paymentReturn !== '') {
      const p: PaymentParam = new PaymentParam();
      p.uri = this.paymentReturn;
      this.stack.pushPathByName('payment', p);
      AppStorage.set<string>('orbit_payment_return', '');
    }
  }

  @Builder
  destinationBuilder(name: string, param: Object) {
    if (name === 'setup') {
      NavDestination() {
        SetupScreen({
          onChanged: () => { this.reload(); },
          onStart: () => {
            this.stack.pop();
            this.stack.pushPathByName('focus', new EmptyParam());
          },
          onBack: () => { this.stack.pop(); },
          onRecharge: () => { this.stack.pushPathByName('recharge', new EmptyParam()); }
        })
      }.hideTitleBar(true)
    } else if (name === 'focus') {
      NavDestination() {
        FocusScreen({
          onChanged: () => { this.reload(); },
          onFinished: () => { this.stack.pop(); },
          onShowResult: (result: SessionResultDto) => {
            this.stack.pop();
            this.stack.pushPathByName('result', result);
          },
          onBack: () => { this.stack.pop(); }
        })
      }.hideTitleBar(true)
    } else if (name === 'recharge') {
      NavDestination() {
        RechargeScreen({ onChanged: () => { this.reload(); }, onBack: () => { this.stack.pop(); } })
      }.hideTitleBar(true)
    } else if (name === 'account') {
      NavDestination() {
        AccountScreen({ onChanged: () => { this.reload(); }, onBack: () => { this.stack.pop(); } })
      }.hideTitleBar(true)
    } else if (name === 'subscription') {
      NavDestination() {
        SubscriptionScreen({ onBack: () => { this.stack.pop(); } })
      }.hideTitleBar(true)
    } else if (name === 'result') {
      NavDestination() {
        ResultScreen({ result: param as SessionResultDto, onBack: () => { this.stack.pop(); } })
      }.hideTitleBar(true)
    } else if (name === 'payment') {
      NavDestination() {
        PaymentReturn({ uri: (param as PaymentParam).uri, onBack: () => { this.stack.pop(); } })
      }.hideTitleBar(true)
    } else if (name === 'relax') {
      NavDestination() {
        RelaxScreen({ onBack: () => { this.stack.pop(); } })
      }.hideTitleBar(true)
    }
  }

  @Builder
  tabContent() {
    if (this.tab === 'records') {
      RecordsScreen()
    } else if (this.tab === 'photon') {
      PhotonScreen({ onRecharge: () => { this.stack.pushPathByName('recharge', new EmptyParam()); } })
    } else if (this.tab === 'profile') {
      SettingsScreen({
        onAccount: () => { this.stack.pushPathByName('account', new EmptyParam()); },
        onSubscription: () => { this.stack.pushPathByName('subscription', new EmptyParam()); },
        onChanged: () => { this.reload(); }
      })
    } else {
      HomeScreen({
        onStartFocus: () => { this.stack.pushPathByName('setup', new EmptyParam()); },
        onOpenFocus: () => { this.stack.pushPathByName('focus', new EmptyParam()); },
        onViewRecords: () => { this.tab = 'records'; },
        onOpenRelax: () => { this.stack.pushPathByName('relax', new EmptyParam()); },
        onShowResult: (result: SessionResultDto) => { this.stack.pushPathByName('result', result); }
      })
    }
  }

  build() {
    Stack() {
      OrbitBackground() {
        Navigation(this.stack) {
        Stack({ alignContent: Alignment.Bottom }) {
          if (this.snapshot.needsConsent) {
            ConsentScreen({ onReady: () => { this.load(); } })
          } else if (!this.snapshot.ready) {
            LoadingView({ text: '连接中…' })
          } else if (this.wide) {
            // 平板 / 折叠屏：侧边导航 + 内容分栏，不拉伸、不遮挡
            Row() {
              Column() {
                Text('知止 Orbit')
                  .fontSize(20)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(OrbitTheme.indigo)
                  .margin({ bottom: 24 })
                ForEach(DEFAULT_TABS, (item: TabItem) => {
                  Row() {
                    Text(item.label)
                      .fontSize(15)
                      .fontWeight(this.tab === item.route ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.tab === item.route ? OrbitTheme.indigo : OrbitTheme.subInk)
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 14, bottom: 14 })
                  .backgroundColor(this.tab === item.route ? '#1A5B6EF5' : Color.Transparent)
                  .borderRadius(OrbitTheme.r14)
                  .margin({ bottom: 6 })
                  .onClick(() => { this.tab = item.route; })
                }, (item: TabItem) => item.route)
              }
              .width(220)
              .height('100%')
              .padding(16)
              .alignItems(HorizontalAlign.Start)
              .backgroundColor('#80FFFFFF')

              Column() {
                this.tabContent()
              }
              .layoutWeight(1)
              .height('100%')
            }
            .width('100%')
            .height('100%')
          } else {
            Column() {
              this.tabContent()
            }
            .width('100%')
            .height('100%')
            .padding({ bottom: 72 })

            LiquidGlassTabBar({
              selected: this.tab,
              onSelect: (route: string) => { this.tab = route; }
            })
          }

          if (this.snapshot.notice !== '') {
            Column() {
              ToastView({ text: this.snapshot.notice })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .onAppear(() => {
              setTimeout(() => {
                this.vm.dismissNotice();
                this.reload();
              }, 2500);
            })
          } else if (this.snapshot.errorMessage !== '') {
            Column() {
              ToastView({ text: this.snapshot.errorMessage, color: '#C4655A' })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .onAppear(() => {
              setTimeout(() => {
                this.vm.dismissError();
                this.reload();
              }, 4000);
            })
          }
        }
        .width('100%')
        .height('100%')
        .onAreaChange((oldValue: Area, newValue: Area) => {
          this.wide = Number(newValue.width) > 600;
        })
      }
      .hideTitleBar(true)
      .mode(NavigationMode.Stack)
      .navDestination(this.destinationBuilder)
      .width('100%')
      .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}
