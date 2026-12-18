import { audio } from '@kit.AudioKit';
import { vibrator } from '@kit.SensorServiceKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { NoiseSourceDto } from '../models/OrbitModels';

/** 呼吸阶段：吸气上扬、屏息低沉、呼气下沉，呼后屏息最轻。 */
export enum RelaxCue {
  INHALE = 'inhale',
  HOLD = 'hold',
  EXHALE = 'exhale',
  HOLD_AFTER = 'holdAfter'
}

interface CueSpec {
  startHz: number;
  endHz: number;
  durationSec: number;
  intensity: number;
  hapticMs: number;
}

class Generator {
  private noise: NoiseSourceDto;
  private b0: number = 0;
  private b1: number = 0;
  private p0: number = 0;
  private p1: number = 0;
  private p2: number = 0;
  private brown: number = 0;
  private phase: number = 0;
  private crackleEnv: number = 0;
  private crackleCountdown: number = 0;
  private sampleRate: number = 48000;

  constructor(noise: NoiseSourceDto, sampleRate: number) {
    this.noise = noise;
    this.sampleRate = sampleRate;
  }

  next(): number {
    let base: number;
    const kind = this.noise.kind;
    if (kind === 'white') {
      base = Math.random() * 2 - 1;
    } else if (kind === 'brown') {
      const w = Math.random() * 2 - 1;
      this.brown = (this.brown + 0.02 * w) / 1.02;
      base = this.brown * 3.5;
    } else {
      const w = Math.random() * 2 - 1;
      this.p0 = 0.99765 * this.p0 + w * 0.0990460;
      this.p1 = 0.96300 * this.p1 + w * 0.2965164;
      this.p2 = 0.57000 * this.p2 + w * 1.0526913;
      base = (this.p0 + this.p1 + this.p2 + w * 0.1848) * 0.28;
    }

    const cutoff = Math.max(40, this.noise.filter.cutoffHz);
    const rc = 1 / (2 * Math.PI * cutoff);
    const a = rc / (rc + 1 / this.sampleRate);
    let filtered: number;
    if (this.noise.filter.type === 'highpass') {
      this.b1 = a * (this.b1 + base - this.b0);
      this.b0 = base;
      filtered = this.b1 - this.b0;
    } else if (this.noise.filter.type === 'bandpass') {
      this.b0 = a * (this.b0 + base - this.b0);
      this.b1 = 0.02 * (this.b1 + this.b0 - this.b1);
      filtered = this.b0 - this.b1;
    } else {
      this.b0 = this.b0 + a * (base - this.b0);
      filtered = this.b0;
    }

    this.phase += 2 * Math.PI * this.noise.lfo.freqHz / this.sampleRate;
    if (this.phase > 2 * Math.PI) { this.phase -= 2 * Math.PI; }
    const lfo = 1.0 - this.noise.lfo.depth * 0.5 * (1.0 - Math.cos(this.phase));
    let out = filtered * lfo;

    if (this.noise.crackle > 0) {
      this.crackleCountdown -= 1 / this.sampleRate;
      if (this.crackleCountdown <= 0) {
        this.crackleCountdown = 1 / Math.max(0.5, this.noise.crackle) * (0.5 + Math.random());
        this.crackleEnv = 0.3 + Math.random() * 0.7;
      }
      this.crackleEnv *= 0.985;
      out += (Math.random() * 2 - 1) * this.crackleEnv * 0.35;
    }
    return Math.max(-1, Math.min(1, out * 2.2));
  }
}

class Voice {
  renderer: audio.AudioRenderer;
  generator: Generator;
  volume: number;
  constructor(renderer: audio.AudioRenderer, generator: Generator, volume: number) {
    this.renderer = renderer;
    this.generator = generator;
    this.volume = volume;
  }
}

/**
 * 白噪声实时合成引擎（鸿蒙）：不依赖音频素材，按服务端参数生成
 * 微风 / 海浪 / 细雨 / 溪流 / 篝火，支持多路叠加混音，离线可用。
 * 同时提供呼吸阶段的短提示音与触感反馈。
 */
export class RelaxAudioEngine {
  private voices: Map<string, Voice> = new Map();
  private sampleRate: number = 48000;

  /** 设置混音：id → 音量 0..1；传空停止全部。 */
  async setMix(mix: Map<string, number>, noises: NoiseSourceDto[]): Promise<void> {
    const keys = Array.from(this.voices.keys());
    for (const id of keys) {
      if (!mix.has(id)) { await this.removeVoice(id); }
    }
    const entries = Array.from(mix.entries());
    for (const entry of entries) {
      const id = entry[0];
      const vol = entry[1];
      const existing = this.voices.get(id);
      if (existing !== undefined) {
        existing.volume = vol;
      } else {
        const noise = noises.find((n: NoiseSourceDto) => n.id === id);
        if (noise !== undefined) { await this.addVoice(id, noise, vol); }
      }
    }
  }

  /** 呼吸阶段切换时调用：播放阶段提示音并触发对应震动。 */
  async playCue(cue: RelaxCue): Promise<void> {
    const spec = RelaxAudioEngine.cueSpec(cue);
    const streamInfo: audio.AudioStreamInfo = {
      samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_48000,
      channels: audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
    };
    const rendererInfo: audio.AudioRendererInfo = {
      usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
      rendererFlags: 0
    };
    const renderer = await audio.createAudioRenderer({ streamInfo, rendererInfo });
    const pcm = RelaxAudioEngine.buildCuePcm(cue, this.sampleRate);
    let offset = 0;
    renderer.on('writeData', (buffer: ArrayBuffer) => {
      const view = new Int16Array(buffer);
      for (let i = 0; i < view.length; i++) {
        view[i] = offset < pcm.length ? pcm[offset++] : 0;
      }
    });
    await renderer.start();
    setTimeout(async () => {
      try {
        await renderer.stop();
        await renderer.release();
      } catch (_) {
        // 页面退出时 renderer 可能已释放，忽略即可
      }
    }, Math.round(spec.durationSec * 1000 + 160));
    RelaxAudioEngine.vibrate(spec.hapticMs);
  }

  private static cueSpec(cue: RelaxCue): CueSpec {
    if (cue === RelaxCue.INHALE) {
      return { startHz: 420, endHz: 660, durationSec: 0.36, intensity: 0.42, hapticMs: 28 };
    }
    if (cue === RelaxCue.HOLD) {
      return { startHz: 260, endHz: 240, durationSec: 0.42, intensity: 0.34, hapticMs: 70 };
    }
    if (cue === RelaxCue.EXHALE) {
      return { startHz: 620, endHz: 330, durationSec: 0.44, intensity: 0.40, hapticMs: 80 };
    }
    return { startHz: 320, endHz: 300, durationSec: 0.20, intensity: 0.26, hapticMs: 18 };
  }

  private static buildCuePcm(cue: RelaxCue, sampleRate: number): Int16Array {
    const spec = RelaxAudioEngine.cueSpec(cue);
    const frames = Math.floor(sampleRate * spec.durationSec);
    const pcm = new Int16Array(frames);
    for (let i = 0; i < frames; i++) {
      const t = i / sampleRate;
      const progress = Math.min(1, t / spec.durationSec);
      const freq = spec.startHz + (spec.endHz - spec.startHz) * progress;
      const attack = Math.min(1, t / 0.018);
      const decay = Math.pow(Math.max(0, 1 - progress), 1.7);
      const wave = Math.sin(2 * Math.PI * freq * t) + 0.22 * Math.sin(4 * Math.PI * freq * t);
      pcm[i] = Math.round(wave * attack * decay * spec.intensity * 0.5 * 32767);
    }
    return pcm;
  }

  private static vibrate(durationMs: number): void {
    try {
      vibrator.startVibration(
        { type: 'time', duration: durationMs },
        { id: 0, usage: 'media' },
        (error: BusinessError) => {
          if (error) {
            // 部分设备/模拟器没有马达，忽略即可
          }
        }
      );
    } catch (_) {
      // 权限被拒绝或设备不支持震动时静默降级
    }
  }

  private async addVoice(id: string, noise: NoiseSourceDto, volume: number): Promise<void> {
    const streamInfo: audio.AudioStreamInfo = {
      samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_48000,
      channels: audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
    };
    const rendererInfo: audio.AudioRendererInfo = {
      usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
      rendererFlags: 0
    };
    const renderer = await audio.createAudioRenderer({ streamInfo, rendererInfo });
    const generator = new Generator(noise, this.sampleRate);
    const voice = new Voice(renderer, generator, volume);
    this.voices.set(id, voice);

    renderer.on('writeData', (buffer: ArrayBuffer) => {
      const view = new Int16Array(buffer);
      for (let i = 0; i < view.length; i++) {
        view[i] = Math.round(voice.generator.next() * voice.volume * 32767);
      }
    });
    await renderer.start();
  }

  private async removeVoice(id: string): Promise<void> {
    const voice = this.voices.get(id);
    if (voice === undefined) { return; }
    this.voices.delete(id);
    try {
      await voice.renderer.stop();
      await voice.renderer.release();
    } catch (e) {
      const err = e as BusinessError;
    }
  }

  async stop(): Promise<void> {
    const keys = Array.from(this.voices.keys());
    for (const id of keys) { await this.removeVoice(id); }
  }
}
