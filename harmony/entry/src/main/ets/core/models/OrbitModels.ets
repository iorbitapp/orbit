/**
 * Orbit 数据模型（对齐 contracts/openapi.yaml、iOS OrbitModels.swift、Android OrbitApi.kt）
 *
 * 约定：工程内部统一使用驼峰；网络层在收发时做 snake_case <-> camelCase 转换。
 * ArkTS 无 Codable，采用 interface + 断言，配合 OrbitApi 的 camelize / snakify。
 */

// ---------- 通用 JSON 转换 ----------

export function camelKey(key: string): string {
  let out: string = '';
  let upperNext: boolean = false;
  for (let i = 0; i < key.length; i++) {
    const c: string = key.charAt(i);
    if (c === '_') {
      upperNext = true;
      continue;
    }
    out += upperNext ? c.toUpperCase() : c;
    upperNext = false;
  }
  return out;
}

export function snakeKey(key: string): string {
  let out: string = '';
  for (let i = 0; i < key.length; i++) {
    const c: string = key.charAt(i);
    if (c >= 'A' && c <= 'Z') {
      out += '_' + c.toLowerCase();
    } else {
      out += c;
    }
  }
  return out;
}

function mapKeys(value: Object, mapper: (key: string) => string): Object {
  if (value === null || value === undefined) {
    return value;
  }
  if (Array.isArray(value)) {
    const source: Object[] = value as Object[];
    const result: Object[] = [];
    for (const item of source) {
      result.push(mapKeys(item, mapper));
    }
    return result;
  }
  if (typeof value === 'object') {
    const source = value as Record<string, Object>;
    const result: Record<string, Object> = {};
    const keys: string[] = Object.keys(source);
    for (const key of keys) {
      result[mapper(key)] = mapKeys(source[key], mapper);
    }
    return result;
  }
  return value;
}

/** 响应：后端 snake_case -> 内部驼峰 */
export function camelize(value: Object): Record<string, Object> {
  return mapKeys(value, camelKey) as Record<string, Object>;
}

/** 请求：内部驼峰 -> 后端 snake_case */
export function snakify(value: Object): Object {
  return mapKeys(value, snakeKey);
}

/** 结算响应存在单字母字段 D/X/R/B，需单独映射 */
export function mapSessionResult(raw: Record<string, Object>): SessionResultDto {
  const o = raw;
  const num = (key: string): number => {
    const v = o[key];
    return typeof v === 'number' ? v as number : 0;
  };
  const str = (key: string): string => {
    const v = o[key];
    return typeof v === 'string' ? v as string : '';
  };
  const arr = (key: string): DeductionDto[] => {
    const v = o[key];
    return Array.isArray(v) ? v as DeductionDto[] : [];
  };
  return {
    sessionId: str('sessionId'),
    status: str('status') === '' ? 'SETTLED' : str('status'),
    deducted: o['d'] !== undefined ? num('d') : num('deducted'),
    exitDeducted: o['x'] !== undefined ? num('x') : num('exitDeducted'),
    released: o['r'] !== undefined ? num('r') : num('released'),
    rewarded: o['b'] !== undefined ? num('b') : num('rewarded'),
    holdAmount: num('holdAmount'),
    before: (o['before'] ?? undefined) as BalanceDto | undefined,
    after: (o['after'] ?? undefined) as BalanceDto | undefined,
    deductions: arr('deductions'),
    protectionReason: str('protectionReason') === '' ? undefined : str('protectionReason'),
    ruleVersion: str('ruleVersion') === '' ? undefined : str('ruleVersion'),
    settledAt: str('settledAt') === '' ? undefined : str('settledAt')
  };
}

// ---------- 账户 ----------

export interface AnonymousAccountRequest {
  deviceId: string;
  consentVersion: string;
  consentAccepted: boolean;
  adultConfirmed: boolean;
}

export interface AnonymousAccountResponse {
  userId: string;
  accessToken: string;
  accountType: string;
  available: number;
  held: number;
}

export interface RealNameDto {
  verificationId?: string;
  status: string;
  provider?: string;
  nameMask?: string;
  idNumberMask?: string;
  isMinor?: boolean;
  failureCode?: string;
  testMode: boolean;
  updatedAt?: string;
}

export interface AccountProfileDto {
  userId: string;
  accountType: string;
  phoneMask?: string;
  phoneBound: boolean;
  realName: RealNameDto;
  isMinor: boolean;
  canStartFocus: boolean;
  consentVersion: string;
}

export interface SmsChallengeDto {
  requestId: string;
  phoneMask: string;
  expiresInSeconds: number;
  resendAfterSeconds: number;
  testMode: boolean;
  testCode?: string;
}

export interface SubscriptionDto {
  plan: string;
  active: boolean;
  status: string;
  provider?: string;
  providerConfigured: boolean;
  productId: string;
  expiresAt?: string;
  autoRenewing: boolean;
  lastVerifiedAt?: string;
  managementUrl: string;
  testMode: boolean;
}

export interface ExperimentAssignmentDto {
  experimentKey: string;
  variant: string;
  params: Record<string, Object>;
  assignmentVersion: string;
  recommendedMinutes: number;
}

export interface ExperimentsResponse { items: ExperimentAssignmentDto[]; }

// ---------- 规则与实验 ----------

export interface ModeSpecDto { durationSec: number; hold: number; }

export interface RuleConfigDto {
  initialPhotons: number;
  photonsPerMinute?: number;
  memberMonthlyPhotons?: number;
  modes: Record<string, ModeSpecDto>;
  touchThresholdSec: number;
  aggregationWindowSec: number;
  capOncePct: number;
  capDailyPct: number;
  categoryRate: Record<string, number>;
  exitDeductPct: number;
  exitDeductionEnabled: boolean;
  rewardEnabled: boolean;
  rewardCoef: number;
  confidenceThreshold: number;
  eventGraceWindowSec: number;
}

export interface RuleEnvelope {
  ruleVersion: string;
  config: RuleConfigDto;
  disclaimer?: string;
}

// ---------- 会话 ----------

export interface SessionCreateRequest {
  mode: string;
  durationSec: number;
  holdAmount: number;
  targetApps: string[];
  whitelistApps: string[];
  ruleVersion: string;
  idempotencyKey: string;
  title?: string;
}

export interface DeductionDto {
  eventId: string;
  category: string;
  appToken: string;
  startAt?: string;
  endAt?: string;
  durationSec: number;
  amount: number;
  reasonCode?: string;
}

export interface BalanceDto { available: number; held: number; }

export interface SessionResultDto {
  sessionId: string;
  status: string;
  deducted: number;
  exitDeducted: number;
  released: number;
  rewarded: number;
  holdAmount: number;
  before?: BalanceDto;
  after?: BalanceDto;
  deductions: DeductionDto[];
  protectionReason?: string;
  ruleVersion?: string;
  settledAt?: string;
}

export interface SessionDto {
  sessionId: string;
  status: string;
  mode: string;
  title?: string;
  durationSec: number;
  holdAmount: number;
  startAt: string;
  plannedEndAt: string;
  endAt?: string;
  ruleVersion: string;
  protectionReason?: string;
  result?: SessionResultDto;
}

export interface SessionsPageDto { items: SessionDto[]; page: number; pageSize: number; }

/** 本地会话（绝对时间毫秒，杀进程后从 Preferences 恢复） */
export interface OrbitSession {
  sessionId: string;
  status: string;
  mode: string;
  title?: string;
  durationSec: number;
  holdAmount: number;
  startAt: number;
  plannedEndAt: number;
  endAt?: number;
  ruleVersion: string;
  protectionReason?: string;
  result?: SessionResultDto;
}

export interface AppRule {
  packageName: string;
  label: string;
  whitelisted: boolean;
}

// ---------- 光子账本与记录 ----------

export interface AccountDto {
  available: number;
  held: number;
  totalEarned: number;
  totalDeducted: number;
  plan?: string;
  monthlyPhotons?: number;
  monthlyPeriod?: string;
  monthlyGranted?: boolean;
}

export interface LedgerItemDto {
  ledgerId: string;
  type: string;
  amount: number;
  availableBefore: number;
  availableAfter: number;
  heldBefore: number;
  heldAfter: number;
  sessionId?: string;
  eventId?: string;
  ruleVersion?: string;
  createdAt: string;
}

export interface LedgerPageDto { items: LedgerItemDto[]; page: number; pageSize: number; }

export interface DailyRecordDto {
  date: string;
  focusDurationSec: number;
  sessions: number;
  completed: number;
  protected: number;
  deductedPhotons: number;
}

export interface RecordsResponse { items: DailyRecordDto[]; }

export interface InsightSummaryDto {
  totalSessions: number;
  completedSessions: number;
  protectedSessions: number;
  completionRate: number;
  focusDurationSec: number;
  deductedPhotons: number;
  returnedCorrections: number;
  netDeductedPhotons: number;
}

export interface CategoryInsightDto {
  category: string;
  eventCount: number;
  durationSec: number;
  deductedPhotons: number;
}

export interface FocusHourDto { hour: number; focusDurationSec: number; }

export interface InsightTrendDto {
  previousFocusDurationSec: number;
  focusChangePct?: number;
  previousCompletionRate: number;
}

export interface InsightsResponse {
  summary: InsightSummaryDto;
  streakDays: number;
  bestFocusHours: FocusHourDto[];
  byCategory: CategoryInsightDto[];
  trend: InsightTrendDto;
  metricVersion: string;
}

export interface AppealDto {
  appealId: string;
  eventId: string;
  status: string;
  reason: string;
  note?: string;
  reviewResult?: string;
  createdAt?: string;
  resolvedAt?: string;
}

// ---------- 支付 ----------

export interface PaymentProductDto {
  productId: string;
  name: string;
  photonAmount: number;
  amountCents: number;
  currency: string;
}

export interface PaymentMethodDto { method: string; enabled: boolean; }

export interface PaymentCatalogDto {
  products: PaymentProductDto[];
  methods: PaymentMethodDto[];
  testMode: boolean;
}

export interface PaymentOrderDto {
  orderId: string;
  orderNo: string;
  productId: string;
  method: string;
  amountCents: number;
  photonAmount: number;
  currency: string;
  status: string;
  cardBindingId?: string;
  expiresAt?: string;
  paidAt?: string;
  createdAt?: string;
}

export interface PaymentOrderActionDto {
  order: PaymentOrderDto;
  paymentUrl?: string;
  testMode: boolean;
}

export interface PaymentOrderStatusDto { order: PaymentOrderDto; }
export interface PaymentOrdersDto { items: PaymentOrderDto[]; }

export interface CreatePaymentOrderRequest {
  productId: string;
  method: string;
  idempotencyKey: string;
  consentAccepted: boolean;
  cardBindingId?: string;
}

export interface BankCardDto {
  bindingId: string;
  status: string;
  bankName?: string;
  cardType?: string;
  last4?: string;
  testMode: boolean;
}

export interface CardBindingActionDto {
  bindingId: string;
  status: string;
  actionUrl?: string;
  testMode: boolean;
}

export interface BankCardsDto { items: BankCardDto[]; }

// ---------- 事件（仅封装，计时模式不调用） ----------

export interface EventUploadDto {
  eventId: string;
  category: string;
  appToken: string;
  startAt: string;
  endAt: string;
  source: string;
  quality: string;
  confidence: number;
}

export interface EventBatchRequest { batchId: string; events: EventUploadDto[]; }
export interface EventBatchResponse {
  accepted: number;
  duplicates: number;
  protected: number;
  items: string[];
}

export interface SettleRequest {
  idempotencyKey: string;
  exitRequested: boolean;
  protectedReason?: string;
}

export interface AppealRequest { reason: string; note?: string; appealKey: string; }
export interface ErrorBody { code: string; message: string; details: Record<string, Object>; }
export interface ErrorEnvelope { error: ErrorBody; }

// ===== 呼吸放松 =====
export interface BreathPatternDto {
  id: string; name: string; description?: string;
  inhaleSec: number; holdSec: number; exhaleSec: number; holdAfterSec: number;
  suggestedCycles: number;
}
export interface NoiseFilterDto { type: string; cutoffHz: number; q: number; }
export interface NoiseLfoDto { freqHz: number; depth: number; }
export interface NoiseSourceDto {
  id: string; name: string; asset?: string; kind: string;
  filter: NoiseFilterDto; lfo: NoiseLfoDto; crackle: number; defaultVolume: number;
}
export interface RelaxConfigDto {
  version: string; patterns: BreathPatternDto[]; noises: NoiseSourceDto[];
  maxMix: number; timerOptionsSec: number[];
  maxTimerSec: number; timerStepSec: number; disclaimer?: string;
}
export interface RelaxSessionRequest {
  patternId: string; noiseId?: string; plannedSec: number; actualSec: number;
  cycles: number; completed: boolean; idempotencyKey: string;
}
export interface RelaxSessionResponse {
  recordId: string; created: boolean; patternId: string; actualSec: number;
}
export interface RelaxDayDto { date: string; sec: number; }
export interface RelaxStatsDto {
  totalSec: number; totalSessions: number; completedSessions: number;
  streakDays: number; byPattern: Record<string, number>; last7Days: RelaxDayDto[];
}

export class RelaxFallback {
  static config(): RelaxConfigDto {
    return {
      version: 'relax-v3',
      patterns: [
        { id: '478', name: '4-7-8 呼吸', description: '吸 4 · 屏 7 · 呼 8', inhaleSec: 4, holdSec: 7, exhaleSec: 8, holdAfterSec: 0, suggestedCycles: 4 },
        { id: 'even', name: '均匀呼吸', description: '吸 4 · 呼 4', inhaleSec: 4, holdSec: 0, exhaleSec: 4, holdAfterSec: 0, suggestedCycles: 8 },
        { id: 'box', name: '箱式呼吸', description: '吸屏呼屏各 4 秒', inhaleSec: 4, holdSec: 4, exhaleSec: 4, holdAfterSec: 4, suggestedCycles: 6 },
        { id: 'belly', name: '腹式深呼吸', description: '吸 4 · 屏 2 · 呼 6', inhaleSec: 4, holdSec: 2, exhaleSec: 6, holdAfterSec: 0, suggestedCycles: 6 },
        { id: 'calm', name: '舒缓呼吸', description: '吸 5 · 呼 5', inhaleSec: 5, holdSec: 0, exhaleSec: 5, holdAfterSec: 0, suggestedCycles: 6 }
      ],
      noises: [
        { id: 'wind', name: '微风', asset: 'wind.pcm', kind: 'pink', filter: { type: 'lowpass', cutoffHz: 520, q: 0.7 }, lfo: { freqHz: 0.08, depth: 0.65 }, crackle: 0, defaultVolume: 0.55 },
        { id: 'ocean', name: '海浪', asset: 'ocean.pcm', kind: 'brown', filter: { type: 'lowpass', cutoffHz: 860, q: 0.7 }, lfo: { freqHz: 0.12, depth: 0.85 }, crackle: 0, defaultVolume: 0.6 },
        { id: 'rain', name: '细雨', asset: 'rain.pcm', kind: 'white', filter: { type: 'highpass', cutoffHz: 900, q: 0.5 }, lfo: { freqHz: 0.4, depth: 0.12 }, crackle: 3, defaultVolume: 0.5 },
        { id: 'stream', name: '溪流', asset: 'stream.pcm', kind: 'pink', filter: { type: 'bandpass', cutoffHz: 1300, q: 0.9 }, lfo: { freqHz: 1.1, depth: 0.35 }, crackle: 0, defaultVolume: 0.5 },
        { id: 'campfire', name: '篝火', asset: 'campfire.pcm', kind: 'brown', filter: { type: 'lowpass', cutoffHz: 420, q: 0.7 }, lfo: { freqHz: 0.15, depth: 0.3 }, crackle: 6, defaultVolume: 0.45 }
      ],
      maxMix: 3, timerOptionsSec: [180, 300, 600, 900, 1800, 3600],
      maxTimerSec: 3600, timerStepSec: 60,
      disclaimer: '呼吸练习为放松辅助，不能替代医疗建议；如感不适请立即停止。'
    };
  }
}
