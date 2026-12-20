// Run with the packaged Node executable and a verified, idle Max Plus service.
// A disposable, loopback-only context leaves the user's browser and history untouched.
const assert = require('node:assert/strict');
const path = require('node:path');
const tools = path.dirname(path.dirname(path.dirname(process.execPath)));
const {chromium} = require(path.join(tools, 'playwright/driver/package'));
const origin = 'http://127.0.0.1:8863';

async function check() {
  const browser = await chromium.launch({
    executablePath: path.join(tools, 'chrome-headless-shell-mac-arm64/chrome-headless-shell'),
    headless: true, chromiumSandbox: true
  });
  try {
    const page = await browser.newPage({serviceWorkers: 'block'});
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    await page.route('**/*', route => new URL(route.request().url()).origin === origin
      ? route.continue() : route.abort());
    await page.goto(origin, {waitUntil: 'networkidle'});
    await page.selectOption('#mode', 'local');
    await page.selectOption('#effort', 'none');
    const question = 'What is 814 multiplied by 27? Answer with the integer only.';
    await page.fill('#input', question);
    const received = page.waitForResponse(origin + '/v1/chat/completions', {timeout: 90000});
    await page.click('#send');
    const response = await received;
    const body = response.request().postDataJSON();
    assert.equal(body.mode, 'local');
    assert.equal(body.reasoning_effort, 'none');
    assert.equal(body.messages.at(-1).content, question);
    assert.equal(body.stream, true);
    assert.equal(response.status(), 200);
    assert.match(response.headers()['content-type'], /^text\/event-stream/);
    await page.waitForSelector('#send[aria-label="Send"]', {timeout: 90000});
    assert.match(await response.text(), /data: \[DONE\]\s*$/);
    const answer = await page.locator('.message.assistant .content').last().innerText();
    assert.match(answer.replaceAll(',', ''), /\b21978\b/);
    assert.deepEqual(errors, []);
    console.log('Web UI passed · local mode · effort off · 21978 · complete stream');
  } finally {
    await browser.close();
  }
}
check().catch(error => { console.error(error); process.exitCode = 1; });
