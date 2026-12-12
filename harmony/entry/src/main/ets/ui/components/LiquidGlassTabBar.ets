import { OrbitTheme } from '../theme/OrbitTheme';

export interface TabItem {
  route: string;
  label: string;
}

/** 与 Android / iOS 完全相同的四个 Tab */
export const DEFAULT_TABS: TabItem[] = [
  { route: 'home', label: '今日' },
  { route: 'records', label: '记录' },
  { route: 'photon', label: '光子' },
  { route: 'profile', label: '我的' }
];

/** 椭圆弧采样，避开 A 命令方向歧义（与 iOS orbitArc 同参数） */
function arcCommands(cx: number, cy: number, rx: number, ry: number,
                     from: number, to: number): string {
  let s: string = '';
  const steps: number = 28;
  for (let i = 0; i <= steps; i++) {
    const rad = (from + (to - from) * (i / steps)) * Math.PI / 180;
    const x = cx + rx * Math.cos(rad);
    const y = cy + ry * Math.sin(rad);
    s += (i === 0 ? 'M' : 'L') + x.toFixed(2) + ' ' + y.toFixed(2) + ' ';
  }
  return s;
}

/** 日出轨道 / 刻度 / 闪电 / 头像+肩弧：与两端自绘图形同一套坐标系（24×24） */
function fillCommands(kind: number): string {
  if (kind === 0) {
    return 'M6 17.28 A6 6 0 0 1 18 17.28 Z';
  }
  if (kind === 2) {
    return 'M13.44 3.36 L7.20 12.96 L11.76 12.96 L10.08 20.64 L17.28 10.08 L12.72 10.08 Z';
  }
  if (kind === 3) {
    return 'M17.76 12.96 A5.76 4.08 0 0 1 6.24 12.96 Z';
  }
  return '';
}

function strokeCommands(kind: number): string {
  let s: string = '';
  if (kind === 0) {
    s += 'M2.88 17.28 L21.12 17.28 ';
  }
  if (kind === 1) {
    s += 'M7.68 17.28 L7.68 12.48 M12 17.28 L12 8.16 ';
    s += 'M16.32 17.28 L16.32 14.40 M4.32 19.20 L19.68 19.20 ';
  }
  return s + arcCommands(12, 11.76, 10.08, 9.36, 202, 338);
}

@Component
struct TabGlyph {
  kind: number = 0;
  selected: boolean = false;

  build() {
    Stack() {
      if (fillCommands(this.kind) !== '') {
        Path()
          .commands(fillCommands(this.kind))
          .fill(this.selected ? OrbitTheme.indigo : OrbitTheme.subInk)
          .strokeWidth(0)
      }
      if (this.kind === 3) {
        Circle({ width: 7.2, height: 7.2 })
          .fill(this.selected ? OrbitTheme.indigo : OrbitTheme.subInk)
          .position({ x: 8.4, y: 5.52 })
      }
      Path()
        .commands(strokeCommands(this.kind))
        .fillOpacity(0)
        .stroke(this.selected ? OrbitTheme.indigo : OrbitTheme.subInk)
        .strokeWidth(this.kind === 1 ? 3.4 : 1.6)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
      Circle({ width: 4.4, height: 4.4 })
        .fill(this.selected ? OrbitTheme.amber : OrbitTheme.subInk)
        .position({ x: 17.48, y: 6.20 })
    }
    .width(24)
    .height(24)
  }
}

/**
 * 悬浮式液态玻璃底栏：毛玻璃半透明底、顶部高光、圆形玻璃透镜、选中态胶囊。
 * 四个图标均为 Path 自绘，与 Android LiquidGlassNavBar.kt / iOS LiquidGlassTabBar.swift 同款。
 */
@Component
export struct LiquidGlassTabBar {
  @Prop selected: string = 'home';
  onSelect: (route: string) => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row()
        .width('100%')
        .height(72)
        .borderRadius(30)
        .backgroundColor(OrbitTheme.glass)
        .backgroundBlurStyle(BlurStyle.Thick)
        .border({ width: 1.25, color: '#8CFFFFFF' })
        .shadow({ radius: 22, color: '#265B6EF5', offsetX: 0, offsetY: 8 })

      // 玻璃折射高光
      Row()
        .width(150)
        .height(1)
        .backgroundColor('#E6FFFFFF')
        .margin({ bottom: 65 })

      Row() {
        ForEach(DEFAULT_TABS, (item: TabItem, index: number) => {
          Column() {
            Stack() {
              Circle({ width: 30, height: 30 })
                .fill(this.selected === item.route ? '#80FFFFFF' : '#4DE8F0FF')
                .border({ width: 0.75, color: '#CCFFFFFF' })
                .shadow({ radius: 8, color: '#1A5B6EF5', offsetX: 0, offsetY: 2 })
              TabGlyph({ kind: index, selected: this.selected === item.route })
            }
            .width(30)
            .height(30)

            Text(item.label)
              .fontSize(11)
              .fontWeight(this.selected === item.route ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selected === item.route ? OrbitTheme.indigo : OrbitTheme.subInk)
              .margin({ top: 2 })
          }
          .layoutWeight(1)
          .padding({ top: 4, bottom: 4 })
          .borderRadius(24)
          .backgroundColor(this.selected === item.route ? '#385B6EF5' : Color.Transparent)
          .onClick(() => {
            animateTo({ duration: 350, curve: Curve.EaseOut }, () => {
              this.onSelect(item.route);
            });
          })
        }, (item: TabItem) => item.route)
      }
      .width('100%')
      .height(72)
      .padding({ left: 6, right: 6 })
    }
    .width('100%')
    .height(72)
  }
}
