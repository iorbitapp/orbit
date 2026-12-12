import { OrbitTheme } from '../theme/OrbitTheme';

/** 白色半透明圆角玻璃卡片（对齐 Android GlassCard / iOS GlassCard） */
@Component
export struct GlassCard {
  @BuilderParam content: () => void;

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(20)
    .borderRadius(OrbitTheme.r26)
    .backgroundColor('#CCFFFFFF')
    .border({ width: 1, color: '#E6FFFFFF' })
    .shadow({ radius: 14, color: '#145B6EF5', offsetX: 0, offsetY: 6 })
  }
}

/** 靛蓝主按钮 */
@Component
export struct PrimaryButton {
  text: string = '';
  isEnabled: boolean = true;
  action: () => void = () => {};

  build() {
    Button(this.text)
      .fontSize(16)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.isEnabled ? OrbitTheme.white : '#8A5B6EF5')
      .backgroundColor(this.isEnabled ? OrbitTheme.indigo : OrbitTheme.primaryContainer)
      .borderRadius(OrbitTheme.r14)
      .height(54)
      .width('100%')
      .enabled(this.isEnabled)
      .onClick(() => this.action())
  }
}

/** 描边幽灵按钮 */
@Component
export struct GhostButton {
  text: string = '';
  action: () => void = () => {};

  build() {
    Button(this.text)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(OrbitTheme.indigo)
      .backgroundColor(Color.Transparent)
      .border({ width: 1, color: '#335B6EF5' })
      .borderRadius(OrbitTheme.r14)
      .height(50)
      .width('100%')
      .onClick(() => this.action())
  }
}

/** 页面标题栏 */
@Component
export struct ScreenHeader {
  title: string = '';
  subtitle: string = '';
  onBack?: () => void;

  build() {
    Row() {
      if (this.onBack) {
        Text('<')
          .fontSize(20)
          .fontColor(OrbitTheme.ink)
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            if (this.onBack) { this.onBack(); }
          })
      }
      Column() {
        Text(this.title)
          .fontSize(20)
          .fontWeight(FontWeight.Medium)
          .fontColor(OrbitTheme.ink)
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(13)
            .fontColor(OrbitTheme.subInk)
            .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }
}

/** 状态胶囊 */
@Component
export struct StatusPill {
  text: string = '';
  color: string = OrbitTheme.mint;

  build() {
    Text(this.text)
      .fontSize(13)
      .fontColor(this.color)
      .padding({ left: 12, right: 12, top: 5, bottom: 5 })
      .backgroundColor('#224FBFA3')
      .borderRadius(20)
  }
}

/** 全局背景：mist 渐变 + 左上靛蓝光斑 + 右下薄荷光斑 */
@Component
export struct OrbitBackground {
  @BuilderParam content: () => void;

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 180,
          colors: [['#F8FAFE', 0.0], ['#F1F5FC', 0.55], ['#F7F5FE', 1.0]]
        })

      Circle({ width: 280, height: 280 })
        .fill('#335B6EF5')
        .blur(60)
        .margin({ right: 200, bottom: 460 })

      Circle({ width: 240, height: 240 })
        .fill('#2E4FBFA3')
        .blur(70)
        .margin({ left: 200, top: 460 })

      Column() {
        this.content()
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}

/** 轻提示 */
@Component
export struct ToastView {
  text: string = '';
  color: string = OrbitTheme.mint;

  build() {
    Text(this.text)
      .fontSize(14)
      .fontColor(OrbitTheme.white)
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .backgroundColor(this.color)
      .borderRadius(20)
      .shadow({ radius: 8, color: '#33000000', offsetX: 0, offsetY: 2 })
      .margin({ top: 44 })
  }
}

/** 加载态 */
@Component
export struct LoadingView {
  text: string = '加载中…';

  build() {
    Column() {
      LoadingProgress().width(36).height(36).color(OrbitTheme.indigo)
      Text(this.text).fontSize(14).fontColor(OrbitTheme.subInk).margin({ top: 12 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }
}

/** 空态 */
@Component
export struct EmptyView {
  text: string = '暂无数据';

  build() {
    Column() {
      Text(this.text)
        .fontSize(14)
        .fontColor(OrbitTheme.subInk)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 32, bottom: 32 })
    .justifyContent(FlexAlign.Center)
  }
}

/** 错误态（含重试） */
@Component
export struct ErrorView {
  text: string = '连接失败';
  action: () => void = () => {};

  build() {
    Column() {
      Text(this.text).fontSize(14).fontColor(OrbitTheme.error).textAlign(TextAlign.Center)
      Text('点击重试')
        .fontSize(14)
        .fontColor(OrbitTheme.indigo)
        .margin({ top: 12 })
        .onClick(() => this.action())
    }
    .width('100%')
    .padding(24)
  }
}

/** 小标题 + 分隔 */
@Builder
export function SectionTitle(text: string) {
  Text(text)
    .fontSize(16)
    .fontWeight(FontWeight.Medium)
    .fontColor(OrbitTheme.ink)
    .margin({ bottom: 10 })
}
