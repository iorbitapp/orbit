import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { OrbitViewModel } from '../../core/storage/OrbitViewModel';
import {
  RelaxConfigDto, RelaxStatsDto, BreathPatternDto, NoiseSourceDto,
  RelaxSessionRequest, RelaxFallback
} from '../../core/models/OrbitModels';
import { OrbitTheme } from '../../ui/theme/OrbitTheme';
import { GlassCard, ScreenHeader } from '../../ui/components/Components';
import { RelaxAudioEngine, RelaxCue } from '../../core/platform/RelaxAudioEngine';

type Phase = 'idle' | 'inhale' | 'hold' | 'exhale' | 'holdAfter';

/** 呼吸放松：节奏引导 + 自然白噪声混音 + 练习记录上报，离线可用。 */
@Component
export struct RelaxScreen {
  @State config: RelaxConfigDto = RelaxFallback.config();
  @State selectedPatternId: string = '478';
  @State selectedTimerSec: number = 300;
  @State mix: Map<string, number> = new Map();
  @State mixVersion: number = 0;
  @State phase: Phase = 'idle';
  @State phaseRemaining: number = 0;
  @State cyclesDone: number = 0;
  @State elapsed: number = 0;
  @State isRunning: boolean = false;
  @State circleScale: number = 0.72;
  @State stats: RelaxStatsDto | undefined = undefined;
  @State finished: boolean = false;
  @State notice: string = '';

  private vm: OrbitViewModel = OrbitViewModel.shared();
  private audio: RelaxAudioEngine = new RelaxAudioEngine();
  private tickTimer: number = -1;
  onBack: () => void = () => {};

  aboutToAppear(): void { this.load(); }
  aboutToDisappear(): void {
    if (this.tickTimer !== -1) { clearInterval(this.tickTimer); this.tickTimer = -1; }
    this.audio.stop();
  }

  private async load(): Promise<void> {
    try {
      const remote = await this.vm.api.relaxConfig();
      if (remote.patterns.length > 0) {
        this.config = remote;
        if (!remote.patterns.some((p: BreathPatternDto) => p.id === this.selectedPatternId)) {
          this.selectedPatternId = remote.patterns[0].id;
        }
        if (remote.timerOptionsSec.length > 0) { this.selectedTimerSec = remote.timerOptionsSec[0]; }
      }
    } catch (_) { /* 用内置兜底 */ }
    try { this.stats = await this.vm.api.relaxStats(); } catch (_) {}
  }

  private pattern(): BreathPatternDto | undefined {
    return this.config.patterns.find((p: BreathPatternDto) => p.id === this.selectedPatternId);
  }

  private phaseSeconds(p: Phase): number {
    const pat = this.pattern();
    if (!pat) { return 4; }
    if (p === 'inhale') { return pat.inhaleSec; }
    if (p === 'hold') { return pat.holdSec; }
    if (p === 'exhale') { return pat.exhaleSec; }
    if (p === 'holdAfter') { return pat.holdAfterSec; }
    return 0;
  }

  private setPhase(p: Phase): void {
    this.phase = p;
    this.phaseRemaining = this.phaseSeconds(p);
    this.circleScale = (p === 'inhale' || p === 'hold') ? 1.0 : 0.72;
    if (this.isRunning) {
      this.audio.playCue(this.cueForPhase(p)).catch((_: Error) => {});
    }
  }

  private advance(): void {
    const pat = this.pattern();
    if (!pat) { return; }
    if (this.phase === 'inhale') {
      this.setPhase(pat.holdSec > 0 ? 'hold' : 'exhale');
    } else if (this.phase === 'hold') {
      this.setPhase('exhale');
    } else if (this.phase === 'exhale') {
      if (pat.holdAfterSec > 0) { this.setPhase('holdAfter'); }
      else { this.cyclesDone++; this.setPhase('inhale'); }
    } else if (this.phase === 'holdAfter') {
      this.cyclesDone++;
      this.setPhase('inhale');
    }
  }

  private applyMix(): void {
    this.audio.setMix(this.mix, this.config.noises, getContext(this) as common.UIAbilityContext);
    this.mixVersion++;
  }

  private startExercise(): void {
    this.isRunning = true;
    if (this.elapsed === 0) { this.setPhase('inhale'); }
    this.applyMix();
    if (this.tickTimer !== -1) { clearInterval(this.tickTimer); }
    this.tickTimer = setInterval(() => {
      if (!this.isRunning) { return; }
      this.elapsed++;
      if (this.elapsed >= this.selectedTimerSec) { this.finishExercise(); return; }
      if (this.phaseRemaining <= 1) { this.advance(); }
      else { this.phaseRemaining--; }
    }, 1000);
  }

  private pauseExercise(): void {
    this.isRunning = false;
    if (this.tickTimer !== -1) { clearInterval(this.tickTimer); this.tickTimer = -1; }
    this.audio.stop();
  }

  private finishExercise(): void {
    this.pauseExercise();
    this.finished = true;
    const pat = this.pattern();
    if (!pat) { return; }
    const req: RelaxSessionRequest = {
      patternId: pat.id,
      noiseId: this.mix.size > 0 ? Array.from(this.mix.keys())[0] : undefined,
      plannedSec: this.selectedTimerSec,
      actualSec: this.elapsed,
      cycles: this.cyclesDone,
      completed: this.elapsed >= this.selectedTimerSec,
      idempotencyKey: util.generateRandomUUID(true)
    };
    this.vm.api.uploadRelaxSession(req)
      .then(() => { return this.vm.api.relaxStats(); })
      .then((s: RelaxStatsDto) => { this.stats = s; })
      .catch((_: Error) => {});
  }

  private phaseLabel(): string {
    if (this.phase === 'inhale') { return '吸气'; }
    if (this.phase === 'hold' || this.phase === 'holdAfter') { return '屏息'; }
    if (this.phase === 'exhale') { return '呼气'; }
    return '准备开始';
  }

  private cueForPhase(p: Phase): RelaxCue {
    if (p === 'inhale') { return RelaxCue.INHALE; }
    if (p === 'hold') { return RelaxCue.HOLD; }
    if (p === 'exhale') { return RelaxCue.EXHALE; }
    return RelaxCue.HOLD_AFTER;
  }

  private timerStep(): number { return Math.max(1, this.config.timerStepSec); }
  private timerMax(): number { return Math.max(this.timerStep(), this.config.maxTimerSec); }

  private totalProgress(): number {
    if (this.selectedTimerSec <= 0) { return 0; }
    return Math.min(1, Math.max(0, this.elapsed / this.selectedTimerSec));
  }

  private phaseProgress(): number {
    const total = this.phaseSeconds(this.phase);
    if (total <= 0) { return 0; }
    return Math.min(1, Math.max(0, (total - this.phaseRemaining) / total));
  }

  private clockText(sec: number): string {
    const value = Math.max(0, Math.floor(sec));
    const mm = Math.floor(value / 60).toString().padStart(2, '0');
    const ss = (value % 60).toString().padStart(2, '0');
    return mm + ':' + ss;
  }

  build() {
    Column() {
      ScreenHeader({
        title: '呼吸放松',
        subtitle: '跟随节奏，慢慢呼吸',
        onBack: () => { this.onBack(); }
      })

      Scroll() {
        Column({ space: 18 }) {
          Text('呼吸方式').fontSize(14).fontColor(OrbitTheme.ink);
          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.config.patterns, (p: BreathPatternDto) => {
                Text(p.name)
                  .fontSize(13)
                  .fontColor(p.id === this.selectedPatternId ? OrbitTheme.white : OrbitTheme.subInk)
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .backgroundColor(p.id === this.selectedPatternId ? OrbitTheme.indigo : OrbitTheme.surfaceVariant)
                  .borderRadius(20)
                  .onClick(() => { if (!this.isRunning) { this.selectedPatternId = p.id; } })
              }, (p: BreathPatternDto) => p.id)
            }
          }.scrollable(ScrollDirection.Horizontal);

          if (this.pattern()) {
            Text(this.pattern()!.description ?? '')
              .fontSize(12).fontColor(OrbitTheme.subInk);
            Text('吸 ' + this.pattern()!.inhaleSec + ' · 屏 ' + this.pattern()!.holdSec +
                 ' · 呼 ' + this.pattern()!.exhaleSec + ' · 每轮 ' +
                 (this.pattern()!.inhaleSec + this.pattern()!.holdSec +
                  this.pattern()!.exhaleSec + this.pattern()!.holdAfterSec) + ' 秒')
              .fontSize(11).fontColor(OrbitTheme.subInk);
          }

          Stack() {
            Circle().width(250).height(250).stroke(OrbitTheme.outline).fill(Color.Transparent);
            Circle()
              .width(220).height(220)
              .fill(OrbitTheme.mint)
              .opacity(0.28)
              .scale({ x: this.circleScale, y: this.circleScale })
              .animation({ duration: this.isRunning ? 1000 : 300, curve: Curve.EaseInOut });
            Circle()
              .width(120).height(120)
              .fill(OrbitTheme.mint)
              .opacity(0.5)
              .scale({ x: this.circleScale, y: this.circleScale })
              .animation({ duration: this.isRunning ? 1000 : 300, curve: Curve.EaseInOut });
            Column() {
              Text(this.phaseLabel()).fontSize(24).fontColor(OrbitTheme.ink);
              if (this.isRunning) {
                Text(this.phaseRemaining.toString())
                  .fontSize(40).fontColor(OrbitTheme.indigo).fontWeight(FontWeight.Lighter);
              } else {
                Text('点击开始').fontSize(13).fontColor(OrbitTheme.subInk);
              }
              if (this.isRunning) {
                Row() {
                  Row().width(this.phaseProgress() * 140).height(3)
                    .backgroundColor(OrbitTheme.mint).borderRadius(2);
                }
                .width(140).height(3)
                .backgroundColor(OrbitTheme.outline).borderRadius(2)
                .margin({ top: 6 });
              }
            }
          }.height(270).width('100%');

          Row() {
            Text('练习时长').fontSize(14).fontColor(OrbitTheme.ink);
            Blank();
            Text((this.selectedTimerSec / 60).toString() + ' 分钟 · 最长 60 分钟')
              .fontSize(12).fontColor(OrbitTheme.indigo);
          }.width('100%');

          if (this.isRunning) {
            Row() {
              Row()
                .width((this.totalProgress() * 100).toString() + '%')
                .height(8)
                .backgroundColor(OrbitTheme.mint)
                .borderRadius(4);
            }
            .width('100%').height(8)
            .backgroundColor(OrbitTheme.surfaceVariant).borderRadius(4);
            Row() {
              Text('已进行 ' + this.clockText(this.elapsed)).fontSize(11).fontColor(OrbitTheme.subInk);
              Blank();
              Text('剩余 ' + this.clockText(this.selectedTimerSec - this.elapsed))
                .fontSize(11).fontColor(OrbitTheme.subInk);
            }.width('100%');
          } else {
            Slider({
              value: this.selectedTimerSec,
              min: this.timerStep(),
              max: this.timerMax(),
              step: this.timerStep(),
              style: SliderStyle.OutSet
            })
              .width('100%')
              .enabled(!this.isRunning)
              .onChange((value: number) => {
                const stepped = Math.round(value / this.timerStep()) * this.timerStep();
                this.selectedTimerSec = Math.min(this.timerMax(), Math.max(this.timerStep(), stepped));
              });
            Row() {
              Text('1 分钟').fontSize(10).fontColor(OrbitTheme.subInk);
              Blank();
              Text('60 分钟').fontSize(10).fontColor(OrbitTheme.subInk);
            }.width('100%');
            Text('拖动横线自定义时长，开始后可查看实时进度')
              .fontSize(11).fontColor(OrbitTheme.subInk);
          }

          Text('自然声（可叠加）').fontSize(14).fontColor(OrbitTheme.ink);
          ForEach(this.config.noises, (noise: NoiseSourceDto) => {
            this.NoiseRowBuilder(noise)
          }, (noise: NoiseSourceDto) => noise.id);

          Row({ space: 12 }) {
            Text(this.isRunning ? '暂停' : (this.elapsed > 0 ? '继续' : '开始练习'))
              .fontSize(15).fontColor(OrbitTheme.white)
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
              .backgroundColor(OrbitTheme.indigo)
              .borderRadius(12)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .onClick(() => { if (this.isRunning) { this.pauseExercise(); } else { this.startExercise(); } });
            if (this.elapsed > 0) {
              Text('结束')
                .fontSize(15).fontColor(OrbitTheme.subInk)
                .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                .backgroundColor(OrbitTheme.surfaceVariant)
                .borderRadius(12)
                .onClick(() => { this.finishExercise(); });
            }
          }

          if (this.stats) {
            GlassCard() {
              Column() {
                Text('我的练习').fontSize(14).fontColor(OrbitTheme.ink);
                Row() {
                  this.StatBuilder(Math.floor(this.stats.totalSec / 60).toString() + ' 分钟', '累计时长');
                  this.StatBuilder(this.stats.totalSessions.toString(), '练习次数');
                  this.StatBuilder(this.stats.streakDays.toString() + ' 天', '连续天数');
                }.width('100%').justifyContent(FlexAlign.SpaceEvenly);
              }
            }
          }

          Text(this.config.disclaimer ?? '呼吸练习为放松辅助，如感不适请立即停止。')
            .fontSize(11).fontColor(OrbitTheme.subInk)
            .textAlign(TextAlign.Center).width('100%');
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 4, bottom: 28 })
      }
      .scrollable(ScrollDirection.Vertical)
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(OrbitTheme.mist)
    .overlay(this.finishOverlay())
  }

  @Builder
  finishOverlay() {
    if (this.finished) {
      Column() {
        Column() {
          Text('练习完成').fontSize(18).fontColor(OrbitTheme.ink);
          Text('本次完成 ' + this.cyclesDone.toString() + ' 轮呼吸，坚持得很好。')
            .fontSize(14).fontColor(OrbitTheme.subInk).margin({ top: 8 });
          Text('好的')
            .fontSize(15).fontColor(OrbitTheme.white)
            .padding({ left: 20, right: 20, top: 8, bottom: 8 })
            .backgroundColor(OrbitTheme.indigo)
            .borderRadius(10)
            .margin({ top: 16 })
            .onClick(() => {
              this.finished = false;
              this.elapsed = 0;
              this.cyclesDone = 0;
              this.phase = 'idle';
            });
        }
        .padding(24)
        .backgroundColor(OrbitTheme.white)
        .borderRadius(OrbitTheme.r20)
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#99000000')
      .justifyContent(FlexAlign.Center)
      .onClick(() => {})
    }
  }

  @Builder
  NoiseRowBuilder(noise: NoiseSourceDto) {
    Row() {
      Text(this.mix.has(noise.id) ? '◉' : '○')
        .fontSize(20)
        .fontColor(this.mix.has(noise.id) ? OrbitTheme.indigo : OrbitTheme.subInk)
        .width(28)
        .onClick(() => {
          if (this.mix.has(noise.id)) { this.mix.delete(noise.id); }
          else if (this.mix.size < this.config.maxMix) { this.mix.set(noise.id, noise.defaultVolume); }
          this.applyMix();
        });
      Text(noise.name).fontSize(13).fontColor(OrbitTheme.ink).width(56);
      Slider({
        value: this.mix.has(noise.id) ? (this.mix.get(noise.id) as number) : noise.defaultVolume,
        min: 0.05,
        max: 1,
        step: 0.01
      })
        .enabled(this.mix.has(noise.id))
        .onChange((value: number, _mode: SliderChangeMode) => {
          if (this.mix.has(noise.id)) { this.mix.set(noise.id, value); this.applyMix(); }
        })
        .selectedColor(OrbitTheme.mint)
        .layoutWeight(1);
      Text(this.mix.has(noise.id) ?
           (Math.round((this.mix.get(noise.id) as number) * 100).toString() + '%') : '关')
        .fontSize(11).fontColor(OrbitTheme.subInk).width(36);
    }.width('100%');
  }

  @Builder
  StatBuilder(value: string, label: string) {
    Column() {
      Text(value).fontSize(17).fontColor(OrbitTheme.indigo);
      Text(label).fontSize(11).fontColor(OrbitTheme.subInk);
    }
  }
}
