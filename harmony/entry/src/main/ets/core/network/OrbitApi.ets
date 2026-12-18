import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import {
  camelize, snakify, mapSessionResult,
  AnonymousAccountResponse, AnonymousAccountRequest, AccountProfileDto, SmsChallengeDto, RealNameDto,
  SubscriptionDto, ExperimentsResponse, RuleEnvelope, SessionDto, SessionsPageDto,
  SessionResultDto, SessionCreateRequest, AccountDto, LedgerPageDto, RecordsResponse,
  InsightsResponse, AppealDto, AppealRequest, PaymentCatalogDto, PaymentOrderActionDto, PaymentOrdersDto,
  PaymentOrderStatusDto, BankCardsDto, BankCardDto, CardBindingActionDto,
  CreatePaymentOrderRequest, SettleRequest,
  EventBatchRequest, EventBatchResponse,
  RelaxConfigDto, RelaxSessionRequest, RelaxSessionResponse, RelaxStatsDto
} from '../models/OrbitModels';

/** 请求体必须显式声明 interface，ArkTS 不接受无类型的对象字面量 */
interface PhoneRequest { phone: string; }
interface CodeRequest { requestId: string; code: string; }
interface PhoneLoginRequest {
  requestId: string;
  code: string;
  deviceId: string;
  consentVersion: string;
  consentAccepted: boolean;
  adultConfirmed: boolean;
}
interface RealNameRequest { name: string; idNumber: string; consentAccepted: boolean; }
interface ReasonRequest { reason: string; }
interface ConsentRequest { consentAccepted: boolean; }

export class ApiError extends Error {
  code: string;
  status: number;

  constructor(code: string, message: string, status: number) {
    super(message);
    this.code = code;
    this.status = status;
  }
}

/** 与 Android / iOS 同一套后端接口；BASE_URL 集中配置 */
export class OrbitApi {
  static readonly BASE_URL: string = 'http://1.15.102.120:8000/';
  static readonly CONSENT_VERSION: string = 'consent-v1';

  token: string = '';
  deviceId: string = '';

  static uuid(): string {
    return util.generateRandomUUID(true);
  }

  private buildUrl(path: string): string {
    return OrbitApi.BASE_URL + path;
  }

  /** 统一请求：token 注入、snake_case 请求体、camelCase 响应、错误码透传 */
  async request(method: http.RequestMethod, path: string, body?: Object,
                idempotencyKey?: string): Promise<Object> {
    const url = this.buildUrl(path);
    const request = http.createHttp();
    const header: Record<string, string> = {
      'Content-Type': 'application/json',
      'Accept': 'application/json'
    };
    if (this.token !== '') {
      header['Authorization'] = 'Bearer ' + this.token;
    }
    if (idempotencyKey) {
      header['Idempotency-Key'] = idempotencyKey;
    }
    const options: http.HttpRequestOptions = {
      method: method,
      header: header,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 15000
    };
    if (body !== undefined) {
      options.extraData = JSON.stringify(snakify(body));
    }
    try {
      const response = await request.request(url, options);
      const code: number = response.responseCode;
      const text: string = typeof response.result === 'string' ? response.result as string : '';
      if (code === 401 || code === 403) {
        throw new ApiError('AUTH_REQUIRED', '登录已过期，请重新开始', code);
      }
      if (code < 200 || code >= 300) {
        let errCode = 'HTTP_' + code.toString();
        let errMessage = '请求失败（' + code.toString() + '）';
        if (text.length > 0) {
          try {
            const env: Record<string, Object> = camelize(JSON.parse(text) as Object);
            const err = env['error'];
            if (err !== undefined) {
              const detail = err as Record<string, Object>;
              const c = detail['code'];
              const m = detail['message'];
              if (typeof c === 'string') { errCode = c as string; }
              if (typeof m === 'string') { errMessage = m as string; }
            }
          } catch (_) {
            // 非 JSON 错误体保留默认提示
          }
        }
        throw new ApiError(errCode, errMessage, code);
      }
      if (text.length === 0) {
        return new Object();
      }
      return camelize(JSON.parse(text) as Object);
    } catch (e) {
      if (e instanceof ApiError) {
        throw e;
      }
      throw new ApiError('NETWORK_ERROR', '网络异常：' + String(e), 0);
    } finally {
      request.destroy();
    }
  }

  // ---------- 账户 ----------

  async createAnonymous(): Promise<AnonymousAccountResponse> {
    const body: AnonymousAccountRequest = {
      deviceId: this.deviceId,
      consentVersion: OrbitApi.CONSENT_VERSION,
      consentAccepted: true,
      adultConfirmed: true
    };
    return await this.request(http.RequestMethod.POST, 'api/v1/account/anonymous', body) as AnonymousAccountResponse;
  }

  async accountProfile(): Promise<AccountProfileDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/account') as AccountProfileDto;
  }

  async requestLoginCode(phone: string): Promise<SmsChallengeDto> {
    const body: PhoneRequest = { phone: phone };
    return await this.request(http.RequestMethod.POST, 'api/v1/auth/phone/code', body) as SmsChallengeDto;
  }

  async requestBindCode(phone: string): Promise<SmsChallengeDto> {
    const body: PhoneRequest = { phone: phone };
    return await this.request(http.RequestMethod.POST, 'api/v1/account/phone/code', body) as SmsChallengeDto;
  }

  async phoneLogin(requestId: string, code: string): Promise<AnonymousAccountResponse> {
    const body: PhoneLoginRequest = {
      requestId: requestId,
      code: code,
      deviceId: this.deviceId,
      consentVersion: OrbitApi.CONSENT_VERSION,
      consentAccepted: true,
      adultConfirmed: true
    };
    return await this.request(http.RequestMethod.POST, 'api/v1/auth/phone/login', body) as AnonymousAccountResponse;
  }

  async bindPhone(requestId: string, code: string): Promise<AccountProfileDto> {
    const body: CodeRequest = { requestId: requestId, code: code };
    return await this.request(http.RequestMethod.POST, 'api/v1/account/phone/bind', body) as AccountProfileDto;
  }

  async verifyRealName(name: string, idNumber: string): Promise<RealNameDto> {
    const body: RealNameRequest = { name: name, idNumber: idNumber, consentAccepted: true };
    return await this.request(http.RequestMethod.POST, 'api/v1/account/real-name', body) as RealNameDto;
  }

  async deleteAccount(): Promise<void> {
    await this.request(http.RequestMethod.DELETE, 'api/v1/account');
  }

  // ---------- 订阅与实验 ----------

  async subscription(): Promise<SubscriptionDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/subscriptions/current') as SubscriptionDto;
  }

  async experiments(): Promise<ExperimentsResponse> {
    return await this.request(http.RequestMethod.GET, 'api/v1/experiments/assignments') as ExperimentsResponse;
  }

  async currentRule(): Promise<RuleEnvelope> {
    return await this.request(http.RequestMethod.GET, 'api/v1/rules/current') as RuleEnvelope;
  }

  // ---------- 会话 ----------

  async createSession(body: SessionCreateRequest): Promise<SessionDto> {
    return await this.request(http.RequestMethod.POST, 'api/v1/sessions', body,
      body.idempotencyKey) as SessionDto;
  }

  async session(id: string): Promise<SessionDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/sessions/' + id) as SessionDto;
  }

  async sessions(page: number = 1, size: number = 20): Promise<SessionsPageDto> {
    return await this.request(http.RequestMethod.GET,
      'api/v1/sessions?page=' + page.toString() + '&page_size=' + size.toString()) as SessionsPageDto;
  }

  async settle(id: string, idempotencyKey: string, exitRequested: boolean = false): Promise<SessionResultDto> {
    const body: SettleRequest = { idempotencyKey: idempotencyKey, exitRequested: exitRequested };
    const raw = await this.request(http.RequestMethod.POST, 'api/v1/sessions/' + id + '/settle',
      body, idempotencyKey) as Record<string, Object>;
    return mapSessionResult(raw);
  }

  async protect(id: string, reason: string): Promise<SessionDto> {
    const body: ReasonRequest = { reason: reason };
    return await this.request(http.RequestMethod.POST, 'api/v1/sessions/' + id + '/protect',
      body) as SessionDto;
  }

  /** 计时模式不采集事件，仅保留契约封装，供平台能力开放后启用 */
  async uploadEvents(sessionId: string, body: EventBatchRequest): Promise<EventBatchResponse> {
    return await this.request(http.RequestMethod.POST,
      'api/v1/sessions/' + sessionId + '/events:batch', body) as EventBatchResponse;
  }

  // ---------- 光子账本与记录 ----------

  async photonAccount(): Promise<AccountDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/photon/account') as AccountDto;
  }

  async ledger(page: number = 1, size: number = 50): Promise<LedgerPageDto> {
    return await this.request(http.RequestMethod.GET,
      'api/v1/photon/ledger?page=' + page.toString() + '&page_size=' + size.toString()) as LedgerPageDto;
  }

  async records(days: number = 7): Promise<RecordsResponse> {
    return await this.request(http.RequestMethod.GET,
      'api/v1/records/daily?days=' + days.toString()) as RecordsResponse;
  }

  async insights(days: number = 30): Promise<InsightsResponse> {
    return await this.request(http.RequestMethod.GET,
      'api/v1/records/insights?days=' + days.toString() + '&timezone=Asia/Shanghai') as InsightsResponse;
  }

  async submitAppeal(eventId: string, reason: string, note?: string): Promise<AppealDto> {
    const body: AppealRequest = { reason: reason, note: note, appealKey: OrbitApi.uuid() };
    return await this.request(http.RequestMethod.POST, 'api/v1/events/' + eventId + '/appeals',
      body) as AppealDto;
  }

  // ---------- 支付 ----------

  async paymentProducts(): Promise<PaymentCatalogDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/payments/products') as PaymentCatalogDto;
  }

  async createPaymentOrder(productId: string, method: string,
                           cardBindingId?: string): Promise<PaymentOrderActionDto> {
    const key = OrbitApi.uuid();
    const body: CreatePaymentOrderRequest = {
      productId: productId,
      method: method,
      idempotencyKey: key,
      consentAccepted: true,
      cardBindingId: cardBindingId
    };
    return await this.request(http.RequestMethod.POST, 'api/v1/payments/orders', body, key) as PaymentOrderActionDto;
  }

  async paymentOrders(): Promise<PaymentOrdersDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/payments/orders') as PaymentOrdersDto;
  }

  async paymentOrder(id: string): Promise<PaymentOrderStatusDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/payments/orders/' + id) as PaymentOrderStatusDto;
  }

  async testConfirmOrder(id: string): Promise<PaymentOrderStatusDto> {
    return await this.request(http.RequestMethod.POST,
      'api/v1/payments/orders/' + id + '/test-confirm') as PaymentOrderStatusDto;
  }

  async bankCards(): Promise<BankCardsDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/payments/cards') as BankCardsDto;
  }

  async startCardBinding(): Promise<CardBindingActionDto> {
    const body: ConsentRequest = { consentAccepted: true };
    return await this.request(http.RequestMethod.POST, 'api/v1/payments/cards/bindings',
      body) as CardBindingActionDto;
  }

  async testConfirmCard(id: string): Promise<BankCardDto> {
    return await this.request(http.RequestMethod.POST,
      'api/v1/payments/cards/bindings/' + id + '/test-confirm') as BankCardDto;
  }

  async unbindCard(id: string): Promise<void> {
    await this.request(http.RequestMethod.DELETE, 'api/v1/payments/cards/' + id);
  }

  async health(): Promise<string> {
    const raw = await this.request(http.RequestMethod.GET, 'api/v1/health') as Record<string, Object>;
    return typeof raw['status'] === 'string' ? raw['status'] as string : '';
  }

  // ---------- 呼吸放松 ----------

  async relaxConfig(): Promise<RelaxConfigDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/relax/config') as RelaxConfigDto;
  }

  async uploadRelaxSession(body: RelaxSessionRequest): Promise<RelaxSessionResponse> {
    return await this.request(http.RequestMethod.POST, 'api/v1/relax/sessions', body) as RelaxSessionResponse;
  }

  async relaxStats(): Promise<RelaxStatsDto> {
    return await this.request(http.RequestMethod.GET, 'api/v1/relax/stats') as RelaxStatsDto;
  }
}
