import { audio } from '@kit.AudioKit';
import { vibrator } from '@kit.SensorServiceKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { NoiseSourceDto } from '../models/OrbitModels';

/** 呼吸阶段：柔和低音量单频滑音，配合不同触感强度。 */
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

class Voice {
  renderer: audio.AudioRenderer;
  pcm: Int16Array;
  cursor: number = 0;
  volume: number = 0;
  targetVolume: number;
  constructor(renderer: audio.AudioRenderer, pcm: Int16Array, volume: number) {
    this.renderer = renderer;
    this.pcm = pcm;
    this.targetVolume = volume;
  }
}

/**
 * 自然声环境音引擎（鸿蒙）：播放内置的真实田野录音（Mixkit 免费许可），
 * 22.05kHz / 16-bit 单声道无缝循环 PCM，支持多路叠加混音。
 * 同时提供柔和的呼吸阶段提示音与触感反馈。
 */
export class RelaxAudioEngine {
  private voices: Map<string, Voice> = new Map();
  private pcmSampleRate: number = 22050;
  private cueSampleRate: number = 48000;
  private context?: common.Context;

  /** 设置混音：id → 音量 0..1；传空停止全部。 */
  async setMix(
    mix: Map<string, number>,
    noises: NoiseSourceDto[],
    context: common.Context
  ): Promise<void> {
    this.context = context;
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
        existing.targetVolume = vol;
      } else {
        const noise = noises.find((n: NoiseSourceDto) => n.id === id);
        const asset = noise !== undefined && noise.asset ? noise.asset : id + '.pcm';
        const pcm = await this.loadPcm(asset);
        if (pcm !== undefined) { await this.addVoice(id, pcm, vol); }
      }
    }
  }

  /** 读取 rawfile/ambience 下的 16-bit 小端单声道 PCM。 */
  private async loadPcm(asset: string): Promise<Int16Array | undefined> {
    const ctx = this.context;
    if (ctx === undefined) { return undefined; }
    try {
      const name = asset.substring(asset.lastIndexOf('/') + 1);
      const data: Uint8Array = await ctx.resourceManager.getRawFileContent('ambience/' + name);
      const bytes = new Uint8Array(data);
      const pcm = new Int16Array(Math.floor(bytes.length / 2));
      for (let i = 0; i < pcm.length; i++) {
        pcm[i] = bytes[i * 2] | (bytes[i * 2 + 1] << 8);
      }
      return pcm;
    } catch (_) {
      return undefined;
    }
  }

  /** 呼吸阶段切换时调用：播放柔和提示音并触发对应震动。 */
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
    const pcm = RelaxAudioEngine.buildCuePcm(cue, this.cueSampleRate);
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
      return { startHz: 392, endHz: 523, durationSec: 0.42, intensity: 0.20, hapticMs: 28 };
    }
    if (cue === RelaxCue.HOLD) {
      return { startHz: 262, endHz: 247, durationSec: 0.40, intensity: 0.16, hapticMs: 70 };
    }
    if (cue === RelaxCue.EXHALE) {
      return { startHz: 494, endHz: 330, durationSec: 0.46, intensity: 0.19, hapticMs: 80 };
    }
    return { startHz: 294, endHz: 277, durationSec: 0.24, intensity: 0.13, hapticMs: 18 };
  }

  private static buildCuePcm(cue: RelaxCue, sampleRate: number): Int16Array {
    const spec = RelaxAudioEngine.cueSpec(cue);
    const frames = Math.floor(sampleRate * spec.durationSec);
    const pcm = new Int16Array(frames);
    for (let i = 0; i < frames; i++) {
      const t = i / sampleRate;
      const progress = Math.min(1, t / spec.durationSec);
      const freq = spec.startHz + (spec.endHz - spec.startHz) * progress;
      const attack = Math.min(1, t / 0.05);
      const decay = Math.pow(Math.max(0, 1 - progress), 1.4);
      pcm[i] = Math.round(Math.sin(2 * Math.PI * freq * t) * attack * decay * spec.intensity * 32767);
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

  private async addVoice(id: string, pcm: Int16Array, volume: number): Promise<void> {
    const streamInfo: audio.AudioStreamInfo = {
      samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_22050,
      channels: audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
    };
    const rendererInfo: audio.AudioRendererInfo = {
      usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
      rendererFlags: 0
    };
    const renderer = await audio.createAudioRenderer({ streamInfo, rendererInfo });
    const voice = new Voice(renderer, pcm, volume);
    this.voices.set(id, voice);

    renderer.on('writeData', (buffer: ArrayBuffer) => {
      const view = new Int16Array(buffer);
      const count = voice.pcm.length;
      for (let i = 0; i < view.length; i++) {
        voice.volume += (voice.targetVolume - voice.volume) * 0.0015;
        if (count > 0) {
          view[i] = Math.round(voice.pcm[voice.cursor] * voice.volume);
          voice.cursor++;
          if (voice.cursor >= count) { voice.cursor = 0; }
        } else {
          view[i] = 0;
        }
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
