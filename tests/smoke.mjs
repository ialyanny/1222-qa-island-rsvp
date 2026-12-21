// Smoke test：node tests/smoke.mjs
// 檢查 index.html 的活動設定一致性與關鍵純函式，不連資料庫。
import { readFileSync } from 'node:fs';
import assert from 'node:assert';

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];

// 1) EVENT 設定：日期星期、餐費試算、起訖時間
const eventSrc = script.match(/const EVENT = (\{[\s\S]*?\n    \});/)[1];
const EVENT = eval('(' + eventSrc + ')');
const start = new Date(EVENT.start);
assert.ok(start < new Date(EVENT.end), '活動結束時間應晚於開始時間');
const weekday = '日一二三四五六'[start.getDay()];
assert.ok(EVENT.dateText.includes(`週${weekday}`), `dateText 星期應為週${weekday}`);
assert.ok(EVENT.shortName.includes(`(${weekday})`), `shortName 星期應為 (${weekday})`);
if (EVENT.adultPrice) {
    assert.ok(EVENT.priceText.includes(EVENT.adultPrice.toLocaleString('en-US')),
        'priceText 應包含 adultPrice');
}

// 2) 純函式：escapeHtml / money / clamp / icsTime
function grab(name) {
    const m = script.match(new RegExp(`function ${name}\\([^\\n]*\\}`))
        || script.match(new RegExp(`function ${name}\\([\\s\\S]*?\\n    \\}`));
    assert.ok(m, `找不到函式 ${name}`);
    return eval('(' + m[0] + ')');
}
const escapeHtml = grab('escapeHtml');
assert.strictEqual(escapeHtml('<img src=x onerror="a">'),
    '&lt;img src=x onerror=&quot;a&quot;&gt;');
assert.strictEqual(grab('money')(1639), '1,639');
assert.strictEqual(grab('clamp')(99, 0, 10), 10);
assert.match(grab('icsTime')(EVENT.start), /^\d{8}T\d{6}Z$/);

// 3) 安全回歸檢查
assert.ok(!script.includes('admin_pin'), '前端不應出現管理員密碼欄位');
assert.ok(script.includes("filter: 'event_id=eq.'"), '即時訂閱應只訂閱本活動');
assert.ok(script.includes('rsvp_list'), '名單應優先走 rsvp_list RPC');
assert.ok(script.includes('^[=+\\-@'), 'CSV 應有公式注入防護');

console.log('smoke ok:', EVENT.id, EVENT.dateText, EVENT.priceText);
