/** 时间工具：全部以绝对时间（毫秒时间戳）为准，避免改系统时间作弊 */
export function parseIso(value: string): number {
  if (!value) {
    return Date.now();
  }
  // 2026-12-12T09:00:00.123456Z / +08:00
  const m = value.match(/^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d+))?(Z|[+-]\d{2}:\d{2})?$/);
  if (!m) {
    const fallback = Date.parse(value);
    return isNaN(fallback) ? Date.now() : fallback;
  }
  const year = Number(m[1]);
  const month = Number(m[2]) - 1;
  const day = Number(m[3]);
  const hour = Number(m[4]);
  const minute = Number(m[5]);
  const second = Number(m[6]);
  const fraction = m[7] ? Number('0.' + m[7]) * 1000 : 0;
  let base = Date.UTC(year, month, day, hour, minute, second) + Math.floor(fraction);
  const zone = m[8];
  if (zone && zone !== 'Z') {
    const sign = zone.charAt(0) === '+' ? 1 : -1;
    const zh = Number(zone.substring(1, 3));
    const zm = Number(zone.substring(4, 6));
    base -= sign * (zh * 60 + zm) * 60 * 1000;
  }
  return base;
}

export function nowIso(): string {
  return new Date().toISOString();
}

export function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

/** 剩余时间展示：>=1h 显示 hh:mm:ss，否则 mm:ss */
export function formatRemaining(ms: number): string {
  const total = Math.max(0, Math.floor(ms / 1000));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const seconds = total % 60;
  return hours > 0
    ? pad2(hours) + ':' + pad2(minutes) + ':' + pad2(seconds)
    : pad2(minutes) + ':' + pad2(seconds);
}

export function dayLabel(date: string): string {
  return date.length >= 10 ? date.substring(5) : date;
}

/** ISO 时间转 MM-dd HH:mm */
export function shortTime(value?: string): string {
  if (!value) {
    return '';
  }
  const ms = parseIso(value);
  const d = new Date(ms);
  return pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()) + ' ' + pad2(d.getHours()) + ':' + pad2(d.getMinutes());
}
