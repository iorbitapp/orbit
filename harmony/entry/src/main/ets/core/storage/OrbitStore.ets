import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { OrbitApi } from '../network/OrbitApi';
import { OrbitSession, AppRule } from '../models/OrbitModels';

/**
 * 本地持久化：token / 同意标记 / deviceId / 活跃会话（绝对时间）/ 意图标签。
 * 对应 Android Room + DataStore 与 iOS OrbitStore 的职责。
 */
export class OrbitStore {
  private static instance: OrbitStore | undefined = undefined;
  private pref: preferences.Preferences | undefined = undefined;

  static shared(): OrbitStore {
    if (!OrbitStore.instance) {
      OrbitStore.instance = new OrbitStore();
    }
    return OrbitStore.instance;
  }

  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.pref) {
      return;
    }
    this.pref = await preferences.getPreferences(context, 'orbit_store');
    if (this.getString('device_id', '') === '') {
      await this.putString('device_id', OrbitApi.uuid());
    }
  }

  private getString(key: string, defaultValue: string): string {
    if (!this.pref) {
      return defaultValue;
    }
    return this.pref.getSync(key, defaultValue) as string;
  }

  private getBool(key: string, defaultValue: boolean): boolean {
    if (!this.pref) {
      return defaultValue;
    }
    return this.pref.getSync(key, defaultValue) as boolean;
  }

  private async putString(key: string, value: string): Promise<void> {
    if (!this.pref) {
      return;
    }
    this.pref.putSync(key, value);
    await this.pref.flush();
  }

  private async putBool(key: string, value: boolean): Promise<void> {
    if (!this.pref) {
      return;
    }
    this.pref.putSync(key, value);
    await this.pref.flush();
  }

  get token(): string { return this.getString('orbit_token', ''); }
  async setToken(value: string): Promise<void> { await this.putString('orbit_token', value); }

  get hasConsented(): boolean { return this.getBool('orbit_consented', false); }
  async setConsented(value: boolean): Promise<void> { await this.putBool('orbit_consented', value); }

  get deviceId(): string { return this.getString('device_id', ''); }

  get sessions(): OrbitSession[] {
    const raw = this.getString('orbit_sessions', '[]');
    try {
      return JSON.parse(raw) as OrbitSession[];
    } catch (_) {
      return [];
    }
  }

  async saveSession(session: OrbitSession): Promise<void> {
    const list = this.sessions;
    const index = list.findIndex((item) => item.sessionId === session.sessionId);
    if (index >= 0) {
      list[index] = session;
    } else {
      list.unshift(session);
    }
    await this.putString('orbit_sessions', JSON.stringify(list));
  }

  get activeSession(): OrbitSession | undefined {
    return this.sessions.find((item) => item.status === 'RUNNING' || item.status === 'ACTIVE');
  }

  get appRules(): AppRule[] {
    const raw = this.getString('orbit_app_rules', '[]');
    try {
      return JSON.parse(raw) as AppRule[];
    } catch (_) {
      return [];
    }
  }

  async saveAppRules(rules: AppRule[]): Promise<void> {
    await this.putString('orbit_app_rules', JSON.stringify(rules));
  }

  /** 切换账户 / 注销时清理本机上一账户缓存 */
  async clearAll(): Promise<void> {
    if (!this.pref) {
      return;
    }
    const id = this.deviceId;
    this.pref.clearSync();
    await this.putString('device_id', id === '' ? OrbitApi.uuid() : id);
    await this.pref.flush();
  }
}
