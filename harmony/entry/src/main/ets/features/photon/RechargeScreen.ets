import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { OrbitViewModel, OrbitSnapshot } from '../../core/storage/OrbitViewModel';
import { PaymentProductDto, PaymentMethodDto, PaymentOrderDto, PaymentOrderActionDto, BankCardDto } from '../../core/models/OrbitModels';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, PrimaryButton, GhostButton, ScreenHeader, EmptyView, SectionTitle } from '../../ui/components/Components';
import { shortTime } from '../../core/util/Time';

/** 充值：档位、支付方式、Web 收银台 scheme 拦截、测试确认、订单轮询 */
@Component
export struct RechargeScreen {
  @State snapshot: OrbitSnapshot = new OrbitSnapshot();
  @State selectedProduct: string = '';
  @State selectedMethod: string = '';
  @State agreed: boolean = false;
  @State checkoutUrl: string = '';
  @State lastAction: PaymentOrderActionDto | undefined = undefined;
  onChanged: () => void = () => {};
  onBack: () => void = () => {};

  private vm: OrbitViewModel = OrbitViewModel.shared();
  private controller: webview.WebviewController = new webview.WebviewController();
  private visible: boolean = false;

  aboutToAppear(): void {
    this.visible = true;
    this.load();
  }

  aboutToDisappear(): void {
    this.visible = false;
  }

  private async load(): Promise<void> {
    await this.vm.loadPaymentData();
    this.snapshot = this.vm.makeSnapshot();
    const products = this.snapshot.paymentCatalog?.products ?? [];
    const methods = this.snapshot.paymentCatalog?.methods ?? [];
    if (products.length > 0 && this.selectedProduct === '') { this.selectedProduct = products[0].productId; }
    if (methods.length > 0 && this.selectedMethod === '') { this.selectedMethod = methods[0].method; }
  }

  private products(): PaymentProductDto[] { return this.snapshot.paymentCatalog?.products ?? []; }
  private methods(): PaymentMethodDto[] { return this.snapshot.paymentCatalog?.methods ?? []; }
  private orders(): PaymentOrderDto[] { return this.snapshot.paymentOrders; }
  private isTestMode(): boolean { return this.snapshot.paymentCatalog?.testMode ?? false; }

  private statusText(status: string): string {
    if (status === 'PAID' || status === 'SUCCEEDED' || status === 'SUCCESS') { return '已支付'; }
    if (status === 'PENDING' || status === 'CREATED' || status === 'INIT') { return '待支付'; }
    if (status === 'FAILED' || status === 'EXPIRED' || status === 'CANCELED' ||
        status === 'CANCELLED' || status === 'CLOSED') { return '已关闭'; }
    return status;
  }

  /** 收银台拦截 alipays:// / weixin://，交给系统拉起外部 App */
  private overrideUrl(request: WebResourceRequest): boolean {
    const url: string = request.getRequestUrl();
    if (url.startsWith('alipays://') || url.startsWith('weixin://')) {
      const ctx = getContext(this) as common.UIAbilityContext;
      ctx.startAbility({ action: 'ohos.want.action.viewData', uri: url }).catch(() => {});
      return true;
    }
    return false;
  }

  private async placeOrder(): Promise<void> {
    if (this.selectedProduct === '' || this.selectedMethod === '' || !this.agreed) { return; }
    const action = await this.vm.createOrder(this.selectedProduct, this.selectedMethod);
    this.snapshot = this.vm.makeSnapshot();
    if (action) {
      this.lastAction = action;
      if (action.paymentUrl) { this.checkoutUrl = action.paymentUrl; }
      this.poll(action.order.orderId);
    }
  }

  /** 页面可见时 2s 一次、最长 5 分钟；只以服务端状态入账 */
  private async poll(orderId: string): Promise<void> {
    const start = Date.now();
    while (this.visible && Date.now() - start < 300000) {
      await new Promise<void>((resolve) => setTimeout(() => resolve(), 2000));
      if (!this.visible) { return; }
      try {
        const status = await this.vm.api.paymentOrder(orderId);
        const state = status.order.status;
        const snap = this.vm.makeSnapshot();
        const list = snap.paymentOrders.slice();
        const idx = list.findIndex((o) => o.orderId === orderId);
        if (idx >= 0) { list[idx] = status.order; }
        snap.paymentOrders = list;
        this.snapshot = snap;
        if (state === 'PAID' || state === 'SUCCEEDED' || state === 'SUCCESS' ||
            state === 'FAILED' || state === 'EXPIRED' || state === 'CANCELED' ||
            state === 'CANCELLED' || state === 'CLOSED') {
          this.checkoutUrl = '';
          await this.vm.refreshAccount();
          this.onChanged();
          return;
        }
      } catch (_) {
        // 网络抖动继续轮询
      }
    }
  }

  private async testConfirm(): Promise<void> {
    if (!this.lastAction) { return; }
    await this.vm.confirmOrder(this.lastAction.order.orderId);
    this.snapshot = this.vm.makeSnapshot();
    this.onChanged();
  }

  private async bindTestCard(): Promise<void> {
    try {
      const action = await this.vm.api.startCardBinding();
      await this.vm.api.testConfirmCard(action.bindingId);
      await this.load();
    } catch (_) {
      // 绑卡能力未开启时保持隐藏
    }
  }

  private async unbind(bindingId: string): Promise<void> {
    try {
      await this.vm.api.unbindCard(bindingId);
      await this.load();
    } catch (_) {
      // 保留列表
    }
  }

  build() {
    Column() {
      ScreenHeader({ title: '充值光子', subtitle: '选择档位并完成支付', onBack: () => this.onBack() })

      Scroll() {
        Column() {
          if (this.isTestMode()) {
            GlassCard() {
              Text('联调测试模式').fontSize(15).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.amber)
              Text('未配置商户凭据时下单会返回 PAYMENT_NOT_CONFIGURED 且不落 pending 单；此处可用「测试确认支付」走完整流程。')
                .fontSize(13)
                .fontColor(OrbitTheme.subInk)
                .margin({ top: 8 })
            }
          }

          Column() {
            SectionTitle('选择档位')
            GlassCard() {
              if (this.products().length === 0) {
                EmptyView({ text: '暂无可充值档位，请稍后重试。' })
              } else {
                ForEach(this.products(), (p: PaymentProductDto) => {
                  Row() {
                    Column() {
                      Text(p.name).fontSize(15).fontColor(OrbitTheme.ink)
                      Text(p.photonAmount.toString() + ' 光子')
                        .fontSize(13)
                        .fontColor(OrbitTheme.subInk)
                        .margin({ top: 4 })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    Text('¥' + (p.amountCents / 100).toFixed(2))
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.selectedProduct === p.productId ? OrbitTheme.indigo : OrbitTheme.subInk)
                    Text(this.selectedProduct === p.productId ? '✓' : '○')
                      .fontSize(16)
                      .fontColor(OrbitTheme.indigo)
                      .margin({ left: 12 })
                  }
                  .width('100%')
                  .padding({ top: 10, bottom: 10 })
                  .backgroundColor(this.selectedProduct === p.productId ? '#145B6EF5' : Color.Transparent)
                  .borderRadius(OrbitTheme.r14)
                  .onClick(() => { this.selectedProduct = p.productId; })
                }, (p: PaymentProductDto) => p.productId)
              }
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 20 })

          Column() {
            SectionTitle('支付方式')
            GlassCard() {
              if (this.methods().length === 0) {
                EmptyView({ text: '暂无可用支付方式，请稍后重试。' })
              } else {
                ForEach(this.methods(), (m: PaymentMethodDto) => {
                  Row() {
                    Text(m.method === 'alipay' ? '支付宝' : (m.method === 'wechat' ? '微信支付' : m.method))
                      .fontSize(15)
                      .fontColor(OrbitTheme.ink)
                      .layoutWeight(1)
                    Text(m.enabled ? (this.selectedMethod === m.method ? '✓' : '○') : '不可用')
                      .fontSize(13)
                      .fontColor(m.enabled ? OrbitTheme.indigo : OrbitTheme.subInk)
                  }
                  .width('100%')
                  .padding({ top: 10, bottom: 10 })
                  .onClick(() => {
                    if (m.enabled) { this.selectedMethod = m.method; }
                  })
                }, (m: PaymentMethodDto) => m.method)
              }
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 20 })

          // 绑卡入口：服务端 ORBIT_CARD_PROVIDER_ENABLED=false 时默认隐藏
          if (this.snapshot.bankCards.length > 0 || this.isTestMode()) {
            Column() {
              SectionTitle('银行卡')
              GlassCard() {
                if (this.snapshot.bankCards.length === 0) {
                  Text('绑卡能力默认关闭，请在钱包中直接选择银行卡支付。')
                    .fontSize(13)
                    .fontColor(OrbitTheme.subInk)
                  if (this.isTestMode()) {
                    Column() {
                      GhostButton({ text: '添加测试银行卡', action: () => { this.bindTestCard(); } })
                    }
                      .margin({ top: 12 })
                  }
                } else {
                  ForEach(this.snapshot.bankCards, (card: BankCardDto) => {
                    Row() {
                      Text((card.bankName ?? '银行卡') + ' **** ' + (card.last4 ?? ''))
                        .fontSize(14)
                        .fontColor(OrbitTheme.ink)
                        .layoutWeight(1)
                      Text(card.status).fontSize(12).fontColor(OrbitTheme.subInk)
                      Text('解绑')
                        .fontSize(13)
                        .fontColor(OrbitTheme.error)
                        .margin({ left: 12 })
                        .onClick(() => { this.unbind(card.bindingId); })
                    }
                    .width('100%')
                    .padding({ top: 8, bottom: 8 })
                  }, (card: BankCardDto) => card.bindingId)
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ top: 20 })
          }

          Row() {
            Toggle({ type: ToggleType.Checkbox, isOn: this.agreed })
              .selectedColor(OrbitTheme.indigo)
              .onChange((v: boolean) => { this.agreed = v; })
            Text('我已阅读并同意《服务条款》与《隐私政策》')
              .fontSize(13)
              .fontColor(OrbitTheme.ink)
              .layoutWeight(1)
              .margin({ left: 8 })
          }
          .width('100%')
          .margin({ top: 20 })

          Column() {
            PrimaryButton({
              text: '立即下单',
              isEnabled: this.agreed && this.selectedProduct !== '' && this.selectedMethod !== '',
              action: () => { this.placeOrder(); }
            })
          }
          .margin({ top: 16 })

          if (this.lastAction) {
            Column() {
              GlassCard() {
                Text('订单号 ' + this.lastAction!.order.orderNo).fontSize(14).fontColor(OrbitTheme.ink)
                Text(this.isTestMode()
                  ? '联调测试模式：订单已创建，点击模拟支付成功'
                  : '请在收银台完成支付，结果以服务端确认为准')
                  .fontSize(13)
                  .fontColor(OrbitTheme.subInk)
                  .margin({ top: 8 })
                if (this.isTestMode()) {
                  Column() {
                    GhostButton({ text: '测试确认支付', action: () => { this.testConfirm(); } })
                  }
                    .margin({ top: 14 })
            }
              }
            }
            .margin({ top: 16 })
          }

          if (this.checkoutUrl !== '') {
            Column() {
              Text('收银台').fontSize(15).fontWeight(FontWeight.Medium).fontColor(OrbitTheme.ink)
              Web({ src: this.checkoutUrl, controller: this.controller })
                .width('100%')
                .height(360)
                .onOverrideUrlLoading((request: WebResourceRequest) => this.overrideUrl(request))
                .margin({ top: 10 })
            }
            .width('100%')
            .padding(16)
            .borderRadius(OrbitTheme.r20)
            .backgroundColor(OrbitTheme.white)
            .margin({ top: 16 })
          }

          Column() {
            SectionTitle('充值订单')
            GlassCard() {
              if (this.orders().length === 0) {
                EmptyView({ text: '暂无充值订单。' })
              } else {
                ForEach(this.orders(), (o: PaymentOrderDto) => {
                  Row() {
                    Column() {
                      Text(o.orderNo).fontSize(13).fontColor(OrbitTheme.ink)
                      Text(o.photonAmount.toString() + ' 光子 · ' + shortTime(o.createdAt))
                        .fontSize(12)
                        .fontColor(OrbitTheme.subInk)
                        .margin({ top: 3 })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    Text(this.statusText(o.status))
                      .fontSize(13)
                      .fontColor(o.status === 'PAID' ? OrbitTheme.success : OrbitTheme.subInk)
                  }
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                }, (o: PaymentOrderDto) => o.orderId)
              }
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
