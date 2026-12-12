import { UIAbility, Want, AbilityConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { OrbitViewModel } from '../core/storage/OrbitViewModel';

/** Stage 模型入口；App Linking 支付回跳在 onNewWant 落地 */
export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.handleWant(want);
  }

  /** 收银台回跳 / 桌面图标再次点击都会走这里 */
  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.handleWant(want);
  }

  private handleWant(want: Want): void {
    const uri: string = want.uri ?? '';
    if (uri.indexOf('out_trade_no=') >= 0 || uri.indexOf('payment/return') >= 0) {
      AppStorage.setOrCreate<string>('orbit_payment_return', uri);
    }
  }

  async onWindowStageCreate(windowStage: window.WindowStage): Promise<void> {
    // 先恢复 token / deviceId / 活跃会话，再加载页面，避免首帧无账户
    await OrbitViewModel.shared().init(this.context);
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        console.error('Orbit: loadContent failed ' + JSON.stringify(err));
      }
    });
  }

  onWindowStageDestroy(): void {
    // 页面销毁时不做额外处理，活跃会话以服务端绝对时间为准
  }
}
