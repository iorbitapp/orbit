import { common } from '@kit.AbilityKit';
import {
  AccountDto, AccountProfileDto, SubscriptionDto, RuleEnvelope, ExperimentsResponse,
  ExperimentAssignmentDto, DailyRecordDto, LedgerItemDto, InsightsResponse,
  PaymentCatalogDto, PaymentOrderDto, BankCardDto, SmsChallengeDto,
  SessionResultDto, SessionCreateRequest, OrbitSession, AppRule, AppealDto,
  PaymentOrderActionDto
} from '../models/OrbitModels';
import { OrbitApi, ApiError } from '../network/OrbitApi';
import { OrbitStore } from './OrbitStore';
import { parseIso } from '../util/Time';

/** 页面渲染用的不可变快照：整体替换 @State 即可触发 ArkUI 刷新 */
export class OrbitSnapshot {
  ready: boolean = false;
  needsConsent: boolean = true;
  online: boolean = true;
  busy: boolean = false;
  errorMessage: string = '';
  notice: string = '';
  account: AccountDto | undefined = undefined;
  profile: AccountProfileDto | undefined = undefined;
  subscription: SubscriptionDto | undefined = undefined;
  rule: RuleEnvelope | undefined = undefined;
  experiments: Record<string, ExperimentAssignmentDto> = {};
  records: DailyRecordDto[] = [];
  ledger: LedgerItemDto[] = [];
  insights: InsightsResponse | undefined = undefined;
  paymentCatalog: PaymentCatalogDto | undefined = undefined;
  paymentOrders: PaymentOrderDto[] = [];
  bankCards: BankCardDto[] = [];
  smsChallenge: SmsChallengeDto | undefined = undefined;
  activeSession: OrbitSession | undefined = undefined;
  sessions: OrbitSession[] = [];
  appRules: AppRule[] = [];
}

/** 全局业务状态单例；组件内禁止直接发网络请求 */
export class OrbitViewModel {
  private static instance: OrbitViewModel | undefined = undefined;

  readonly api: OrbitApi = new OrbitApi();
  readonly store: OrbitStore = OrbitStore.shared();

  ready: boolean = false;
  needsConsent: boolean = true;
  online: boolean = true;
  busy: boolean = false;
  errorMessage: string = '';
  notice: string = '';

  account: AccountDto | undefined = undefined;
  profile: AccountProfileDto | undefined = undefined;
  subscription: SubscriptionDto | undefined = undefined;
  rule: RuleEnvelope | undefined = undefined;
  experiments: Record<string, ExperimentAssignmentDto> = {};
  records: DailyRecordDto[] = [];
  ledger: LedgerItemDto[] = [];
  insights: InsightsResponse | undefined = undefined;
  paymentCatalog: PaymentCatalogDto | undefined = undefined;
  paymentOrders: PaymentOrderDto[] = [];
  bankCards: BankCardDto[] = [];
  smsChallenge: SmsChallengeDto | undefined = undefined;

  static shared(): OrbitViewModel {
    if (!OrbitViewModel.instance) {
      OrbitViewModel.instance = new OrbitViewModel();
    }
    return OrbitViewModel.instance;
  }

  async init(context: common.UIAbilityContext): Promise<void> {
    await this.store.init(context);
    this.api.deviceId = this.store.deviceId;
    this.api.token = this.store.token;
    if (this.store.hasConsented && this.api.token !== '') {
      await this.refresh();
    } else {
      this.ready = true;
      this.needsConsent = true;
    }
  }

  makeSnapshot(): OrbitSnapshot {
    const s = new OrbitSnapshot();
    s.ready = this.ready;
    s.needsConsent = this.needsConsent;
    s.online = this.online;
    s.busy = this.busy;
    s.errorMessage = this.errorMessage;
    s.notice = this.notice;
    s.account = this.account;
    s.profile = this.profile;
    s.subscription = this.subscription;
    s.rule = this.rule;
    s.experiments = this.experiments;
    s.records = this.records;
    s.ledger = this.ledger;
    s.insights = this.insights;
    s.paymentCatalog = this.paymentCatalog;
    s.paymentOrders = this.paymentOrders;
    s.bankCards = this.bankCards;
    s.smsChallenge = this.smsChallenge;
    s.activeSession = this.store.activeSession;
    s.sessions = this.store.sessions;
    s.appRules = this.store.appRules;
    return s;
  }

  private fail(e: Object): void {
    if (e instanceof ApiError) {
      this.errorMessage = e.message;
      if (e.code === 'AUTH_REQUIRED') {
        this.needsConsent = true;
      }
    } else {
      this.errorMessage = '网络异常，请稍后重试';
    }
    this.online = false;
  }

  // ---------- 启动与刷新 ----------

  async refresh(): Promise<void> {
    this.busy = true;
    try {
      if (this.api.token === '') {
        const acc = await this.api.createAnonymous();
        this.api.token = acc.accessToken;
        await this.store.setToken(acc.accessToken);
        await this.store.setConsented(true);
      }
      this.rule = await this.api.currentRule();

      // 逐项容错：单项失败不影响首页骨架
      try { this.account = await this.api.photonAccount(); } catch (_) { /* 保留旧值 */ }
      try { this.records = (await this.api.records(7)).items; } catch (_) { /* 保留旧值 */ }
      try { this.ledger = (await this.api.ledger(1, 50)).items; } catch (_) { /* 保留旧值 */ }
      try { this.profile = await this.api.accountProfile(); } catch (_) { /* 保留旧值 */ }
      try { this.subscription = await this.api.subscription(); } catch (_) { /* 保留旧值 */ }
      try { this.insights = await this.api.insights(30); } catch (_) { /* 保留旧值 */ }
      try {
        const exp: ExperimentsResponse = await this.api.experiments();
        const map: Record<string, ExperimentAssignmentDto> = {};
        for (const item of exp.items) {
          map[item.experimentKey] = item;
        }
        this.experiments = map;
      } catch (_) { /* 保留旧值 */ }

      this.ready = true;
      this.needsConsent = false;
      this.online = true;
      this.errorMessage = '';
    } catch (e) {
      this.ready = true;
      this.fail(e);
    } finally {
      this.busy = false;
    }
  }

  async createAnonymousAccount(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try {
      const acc = await this.api.createAnonymous();
      this.api.token = acc.accessToken;
      await this.store.setToken(acc.accessToken);
      await this.store.setConsented(true);
      this.needsConsent = false;
      await this.refresh();
    } catch (e) {
      this.fail(e);
    } finally {
      this.busy = false;
    }
  }

  // ---------- 账户 ----------

  async requestPhoneCode(phone: string, login: boolean): Promise<void> {
    if (phone === '' || this.busy) { return; }
    this.busy = true;
    try {
      this.smsChallenge = login
        ? await this.api.requestLoginCode(phone)
        : await this.api.requestBindCode(phone);
    } catch (e) {
      this.fail(e);
    } finally {
      this.busy = false;
    }
  }

  async bindPhone(code: string): Promise<void> {
    if (!this.smsChallenge) { return; }
    this.busy = true;
    try {
      this.profile = await this.api.bindPhone(this.smsChallenge.requestId, code);
      this.smsChallenge = undefined;
      this.notice = '手机号已绑定，原有光子与任务记录已保留';
    } catch (e) {
      this.fail(e);
    } finally {
      this.busy = false;
    }
  }

  async phoneLogin(code: string): Promise<void> {
    if (!this.smsChallenge) { return; }
    this.busy = true;
    try {
      const acc = await this.api.phoneLogin(this.smsChallenge.requestId, code);
      this.api.token = acc.accessToken;
      await this.store.setToken(acc.accessToken);
      await this.store.setConsented(true);
      this.smsChallenge = undefined;
      await this.refresh();
    } catch (e) {
      this.fail(e);
    } finally {
      this.busy = false;
    }
  }

  async verifyRealName(name: string, idNumber: string): Promise<void> {
    this.busy = true;
    try {
      const result = await this.api.verifyRealName(name, idNumber);
      if (this.profile) {
        this.profile.realName = result;
      } else {
        this.profile = await this.api.accountProfile();
      }
      this.notice = result.status === 'verified' ? '实名认证通过' : '实名结果已更新';
    } catch (e) {
      this.fail(e);
    } finally {
      this.busy = false;
    }
  }

  async deleteAccount(): Promise<void> {
    this.busy = true;
    try {
      await this.api.deleteAccount();
      await this.store.clearAll();
      this.api.token = '';
      this.api.deviceId = this.store.deviceId;
      this.needsConsent = true;
      this.account = undefined;
      this.profile = undefined;
    } catch (e) {
      this.fail(e);
    } finally {
      this.busy = false;
    }
  }

  // ---------- 意图标签（计时模式不读取真实应用清单） ----------

  async addRule(label: string, whitelisted: boolean): Promise<void> {
    const rules = this.store.appRules;
    const exists = rules.some((r) => r.label === label && r.whitelisted === whitelisted);
    if (!exists) {
      rules.push({ packageName: 'intent.' + OrbitApi.uuid(), label: label, whitelisted: whitelisted });
      await this.store.saveAppRules(rules);
    }
  }

  async removeRule(packageName: string): Promise<void> {
    const rules = this.store.appRules.filter((r) => r.packageName !== packageName);
    await this.store.saveAppRules(rules);
  }

  // ---------- 专注会话（计时模式） ----------

  async startSession(mode: string, durationMin: number, hold: number, title: string): Promise<boolean> {
    if (!this.rule) { return false; }
    this.busy = true;
    try {
      const rules = this.store.appRules;
      const body: SessionCreateRequest = {
        mode: mode,
        durationSec: durationMin * 60,
        holdAmount: hold,
        targetApps: rules.filter((r) => !r.whitelisted).map((r) => r.packageName),
        whitelistApps: rules.filter((r) => r.whitelisted).map((r) => r.packageName),
        ruleVersion: this.rule.ruleVersion,
        idempotencyKey: OrbitApi.uuid(),
        title: title === '' ? undefined : title
      };
      const dto = await this.api.createSession(body);
      const session: OrbitSession = {
        sessionId: dto.sessionId,
        status: dto.status,
        mode: dto.mode,
        title: dto.title,
        durationSec: dto.durationSec,
        holdAmount: dto.holdAmount,
        startAt: parseIso(dto.startAt),
        plannedEndAt: parseIso(dto.plannedEndAt),
        ruleVersion: dto.ruleVersion
      };
      await this.store.saveSession(session);
      return true;
    } catch (e) {
      this.fail(e);
      return false;
    } finally {
      this.busy = false;
    }
  }

  /** 到点 / 提前结束时结算，键按 session + 退出标记稳定生成，重试不会重复结算 */
  async settleActive(exitRequested: boolean = false): Promise<SessionResultDto | undefined> {
    const active = this.store.activeSession;
    if (!active) { return undefined; }
    this.busy = true;
    try {
      const key = active.sessionId + ':settle:' + (exitRequested ? 'exit' : 'done');
      const result = await this.api.settle(active.sessionId, key, exitRequested);
      const done: OrbitSession = {
        sessionId: active.sessionId,
        status: exitRequested ? 'EXIT' : 'SETTLED',
        mode: active.mode,
        title: active.title,
        durationSec: active.durationSec,
        holdAmount: active.holdAmount,
        startAt: active.startAt,
        plannedEndAt: active.plannedEndAt,
        endAt: Date.now(),
        ruleVersion: active.ruleVersion,
        protectionReason: active.protectionReason,
        result: result
      };
      await this.store.saveSession(done);
      await this.refreshAccount();
      return result;
    } catch (e) {
      this.fail(e);
      return undefined;
    } finally {
      this.busy = false;
    }
  }

  async protectActive(reason: string): Promise<boolean> {
    const active = this.store.activeSession;
    if (!active) { return false; }
    this.busy = true;
    try {
      const dto = await this.api.protect(active.sessionId, reason);
      await this.store.saveSession({
        sessionId: active.sessionId,
        status: dto.status,
        mode: active.mode,
        title: active.title,
        durationSec: active.durationSec,
        holdAmount: active.holdAmount,
        startAt: active.startAt,
        plannedEndAt: active.plannedEndAt,
        endAt: Date.now(),
        ruleVersion: active.ruleVersion,
        protectionReason: dto.protectionReason ?? reason
      });
      return true;
    } catch (e) {
      this.fail(e);
      return false;
    } finally {
      this.busy = false;
    }
  }

  /** 从服务端恢复会话（杀进程重启后以绝对时间为准） */
  async recoverSession(): Promise<void> {
    const active = this.store.activeSession;
    if (!active) { return; }
    try {
      const dto = await this.api.session(active.sessionId);
      if (dto.status !== 'RUNNING' && dto.status !== 'ACTIVE') {
        await this.store.saveSession({
          sessionId: active.sessionId,
          status: dto.status,
          mode: active.mode,
          title: active.title,
          durationSec: active.durationSec,
          holdAmount: active.holdAmount,
          startAt: parseIso(dto.startAt),
          plannedEndAt: parseIso(dto.plannedEndAt),
          endAt: dto.endAt ? parseIso(dto.endAt) : active.endAt,
          ruleVersion: active.ruleVersion,
          protectionReason: dto.protectionReason ?? active.protectionReason
        });
      }
    } catch (_) {
      // 离线时沿用本地绝对时间
    }
  }

  async refreshAccount(): Promise<void> {
    try { this.account = await this.api.photonAccount(); } catch (_) { /* 保留旧值 */ }
    try { this.ledger = (await this.api.ledger(1, 50)).items; } catch (_) { /* 保留旧值 */ }
    try { this.records = (await this.api.records(7)).items; } catch (_) { /* 保留旧值 */ }
  }

  async submitAppeal(eventId: string, reason: string, note: string): Promise<AppealDto | undefined> {
    try {
      const dto = await this.api.submitAppeal(eventId, reason, note === '' ? undefined : note);
      this.notice = '申诉已提交，结果不可变可追溯';
      return dto;
    } catch (e) {
      this.fail(e);
      return undefined;
    }
  }

  // ---------- 支付 ----------

  async loadPaymentData(): Promise<void> {
    try { this.paymentCatalog = await this.api.paymentProducts(); } catch (_) { /* 保留旧值 */ }
    try { this.paymentOrders = (await this.api.paymentOrders()).items; } catch (_) { /* 保留旧值 */ }
    try { this.bankCards = (await this.api.bankCards()).items; } catch (_) { /* 保留旧值 */ }
  }

  async createOrder(productId: string, method: string): Promise<PaymentOrderActionDto | undefined> {
    this.busy = true;
    try {
      const action = await this.api.createPaymentOrder(productId, method);
      await this.loadPaymentData();
      return action;
    } catch (e) {
      this.fail(e);
      return undefined;
    } finally {
      this.busy = false;
    }
  }

  async confirmOrder(id: string): Promise<void> {
    this.busy = true;
    try {
      await this.api.testConfirmOrder(id);
      await this.loadPaymentData();
      await this.refreshAccount();
      this.notice = '支付成功，光子已到账';
    } catch (e) {
      this.fail(e);
    } finally {
      this.busy = false;
    }
  }

  /** 支付回跳轮询：页面可见时 2s 一次、最长 5 分钟，仅以服务端状态入账 */
  async pollOrder(id: string, timeoutMs: number = 300000): Promise<string> {
    const start = Date.now();
    while (Date.now() - start < timeoutMs) {
      try {
        const status = await this.api.paymentOrder(id);
        const state = status.order.status;
        if (state === 'PAID' || state === 'SUCCEEDED' || state === 'SUCCESS' ||
            state === 'FAILED' || state === 'CANCELED' || state === 'CANCELLED' ||
            state === 'EXPIRED' || state === 'CLOSED') {
          return state;
        }
      } catch (_) {
        // 网络抖动继续轮询
      }
      await new Promise<void>((resolve) => setTimeout(() => resolve(), 2000));
    }
    return 'TIMEOUT';
  }

  dismissNotice(): void { this.notice = ''; }
  dismissError(): void { this.errorMessage = ''; }
}
