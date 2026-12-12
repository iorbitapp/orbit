import { OrbitViewModel } from '../../core/storage/OrbitViewModel';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, PrimaryButton, ScreenHeader, LoadingView, StatusPill } from '../../ui/components/Components';

/** 支付回跳落地：解析 out_trade_no，按服务端状态轮询，不参与入账判定 */
@Component
export struct PaymentReturn {
  param: Record<string, Object> = {};
  @State status: string = '';
  @State orderId: string = '';
  @State message: string = '正在确认支付结果…';
  onBack: () => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();
  private visible: boolean = false;

  aboutToAppear(): void {
    this.visible = true;
    this.orderId = this.parseOrderId();
    if (this.orderId === '') {
      this.status = 'INVALID';
      this.message = '未识别到订单号，请返回充值页查看订单列表。';
      return;
    }
    this.poll();
  }

  aboutToDisappear(): void {
    this.visible = false;
  }

  private parseOrderId(): string {
    const uri = typeof this.param['uri'] === 'string' ? this.param['uri'] as string : '';
    const idx = uri.indexOf('out_trade_no=');
    if (idx >= 0) {
      const rest = uri.substring(idx + 'out_trade_no='.length);
      const end = rest.indexOf('&');
      return end >= 0 ? rest.substring(0, end) : rest;
    }
    return typeof this.param['orderId'] === 'string' ? this.param['orderId'] as string : '';
  }

  /** 页面可见时 2s 一次、最长 5 分钟；只以服务端状态入账 */
  private async poll(): Promise<void> {
    const start = Date.now();
    while (this.visible && Date.now() - start < 300000) {
      try {
        const result = await this.vm.api.paymentOrder(this.orderId);
        const state = result.order.status;
        if (state === 'PAID' || state === 'SUCCEEDED' || state === 'SUCCESS') {
          this.status = state;
          this.message = '支付成功，光子已到账（以服务端确认为准）';
          await this.vm.refreshAccount();
          return;
        }
        if (state === 'FAILED' || state === 'CANCELED' || state === 'CANCELLED' ||
            state === 'EXPIRED' || state === 'CLOSED') {
          this.status = state;
          this.message = '订单已关闭，未发生入账';
          return;
        }
      } catch (_) {
        // 网络抖动继续轮询
      }
      await new Promise<void>((resolve) => setTimeout(() => resolve(), 2000));
    }
    if (this.visible) {
      this.status = 'TIMEOUT';
      this.message = '暂未查询到支付结果，请稍后在充值订单中查看';
    }
  }

  build() {
    Column() {
      ScreenHeader({ title: '支付结果', subtitle: '订单号 ' + this.orderId, onBack: () => this.onBack() })

      Scroll() {
        Column() {
          if (this.status === '' && this.orderId !== '') {
            LoadingView({ text: this.message })
          } else {
            GlassCard() {
              Row() {
                Text('订单状态').fontSize(16).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.ink).layoutWeight(1)
                StatusPill({ text: this.status === '' ? '待确认' : this.status })
              }
              .width('100%')
              Text(this.message).fontSize(14).fontColor(OrbitTheme.subInk).margin({ top: 12 })
              Text('充值入账只以服务端订单状态为准，重复通知不会重复入账。')
                .fontSize(13)
                .fontColor(OrbitTheme.subInk)
                .margin({ top: 10 })
            }
            PrimaryButton({ text: '返回', action: () => this.onBack() })
              .margin({ top: 24, bottom: 32 })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }
}
