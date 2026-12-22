// Default: synthetic same-origin routes in a disposable headless browser; no live service.
// WEB_CHAT_PLAYWRIGHT and WEB_CHAT_CHROMIUM can select existing local tools.
// --live retains the opt-in local-service smoke check.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const tools = path.dirname(path.dirname(path.dirname(process.execPath)));
const candidates = [process.env.WEB_CHAT_PLAYWRIGHT, path.join(tools, 'playwright/driver/package'),
  path.join(os.homedir(), '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright-core')].filter(Boolean);
let chromium;
for (const candidate of candidates) { try { ({chromium} = require(candidate)); break; } catch {} }
assert.ok(chromium, 'Use an existing Playwright installation via WEB_CHAT_PLAYWRIGHT');
const origin = 'http://127.0.0.1:8863';
const root = path.resolve(__dirname, '../Service/app');
const html = fs.readFileSync(path.join(root, 'chat.html'), 'utf8');
const fullModel = {id: 'max-plus', binding: 'runtime-A', input_modalities: ['text', 'image', 'pdf'],
  limits: {image_bytes: 100000, pdf_bytes: 100000}, reasoning: {thinks: true, efforts: ['low', 'high']}};
const textModel = {...fullModel, id: 'mlx-lm', binding: 'runtime-B', input_modalities: ['text']};
// Markdown is outside these recovery tests. Keep its interface but use no remote assets.
const markdownFixture = `window.markdownLinks=()=>{};window.markdownit=()=>({use(){return this},renderer:{rules:{fence(){return ''},code_block(){return ''}},renderToken(){return ''},render(tokens){return tokens.map(t=>t.content).join('').replaceAll('&','&amp;').replaceAll('<','&lt;')}},utils:{escapeHtml:s=>s,unescapeAll:s=>s},parse(s){return [{content:s}]},options:{}});`;
async function fixture(browser, storageState) {
  const context = await browser.newContext({serviceWorkers: 'block', ...(storageState ? {storageState} : {})});
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  page.on('dialog', dialog => dialog.accept());
  let model = fullModel, posts = [], responder = route => route.fulfill({status: 200,
    contentType: 'text/event-stream', body: 'data: {"choices":[{"delta":{"content":"answer"}}]}\n\ndata: [DONE]\n\n'});
  await context.route('**/*', async route => {
    const url = new URL(route.request().url());
    if (url.origin !== origin) return route.abort();
    if (url.pathname === '/v1/models') return route.fulfill({json: {data: [model]}});
    if (url.pathname === '/v1/chat/completions') { posts.push(route.request().postDataJSON()); return responder(route); }
    if (url.pathname === '/') return route.fulfill({contentType: 'text/html', body: html});
    if (url.pathname === '/controls.js' || url.pathname === '/controls.css') return route.fulfill({path: path.join(root, url.pathname.slice(1))});
    if (url.pathname.endsWith('.js')) return route.fulfill({contentType: 'application/javascript', body: markdownFixture});
    return route.fulfill({body: ''});
  });
  await page.goto(origin, {waitUntil: 'networkidle'});
  assert.deepEqual(errors, []);
  await page.waitForFunction(() => modelMetadata?.id === 'max-plus');
  return {context, page, errors, posts, model(value) { model = value; }, respond(value) {responder = value;}};
}
async function idle(page) { await page.waitForFunction(() => !controller && !validating); }
async function focus(page) { await page.evaluate(() => window.dispatchEvent(new Event('focus'))); await page.waitForFunction(() => modelRequest > 1); }
async function send(page, text) { await page.fill('#input', text); await page.click('#send'); await idle(page); }
async function checks(browser) {
  const f = await fixture(browser), {page} = f;
  await page.selectOption('#mode', 'web');
  await page.selectOption('#effort', 'high');
  let release;
  f.respond(route => new Promise(resolve => { release = () => resolve(route.fulfill({contentType: 'text/event-stream',
    body: 'data: {"choices":[{"delta":{"content":"partial answer"}}]}\n\n'})); }));
  await page.fill('#input', 'outgoing');
  await page.setInputFiles('#file-input', {name: 'old.png', mimeType: 'image/png', buffer: Buffer.from('old')});
  await page.waitForFunction(() => attachments[0]?.url);
  await page.click('#send');
  await page.waitForFunction(() => Boolean(controller));
  await page.fill('#input', 'new draft');
  await page.setInputFiles('#file-input', {name: 'new.png', mimeType: 'image/png', buffer: Buffer.from('new')});
  await page.waitForFunction(() => attachments[0]?.url);
  release(); await idle(page);
  assert.equal(f.posts.length, 1);
  assert.equal(f.posts[0].model, fullModel.id);
  assert.equal(f.posts[0].model_binding, fullModel.binding);
  assert.equal(f.posts[0].mode, 'web');
  assert.equal(f.posts[0].reasoning_effort, 'high');
  assert.equal(await page.inputValue('#input'), 'new draft');
  assert.deepEqual(await page.evaluate(() => attachments.map(x => x.name)), ['new.png']);
  assert.match(await page.locator('#recovery').innerText(), /Incomplete answer.*partial answer/);
  const state = await page.evaluate(() => JSON.parse(localStorage.getItem(recoveryKey)));
  assert.equal(state.failed[0].text, 'outgoing');
  assert.equal(state.failed[0].mode, 'web');
  assert.equal(state.failed[0].effort, 'high');
  assert.equal(state.failed[0].attachments[0].name, 'old.png');
  const exported = await f.context.storageState();
  const imported = await fixture(browser, exported);
  assert.equal(await imported.page.inputValue('#input'), 'new draft');
  assert.deepEqual(await imported.page.evaluate(() => JSON.parse(localStorage.getItem(recoveryKey))), state);
  assert.equal(imported.posts.length, 0);
  await imported.context.close();
  await page.reload({waitUntil: 'networkidle'});
  assert.equal(await page.inputValue('#input'), 'new draft');
  assert.match(await page.locator('#recovery').innerText(), /partial answer/);
  assert.equal(f.posts.length, 1, 'reload does not resend');
  await page.click('#new-chat');
  assert.equal(await page.inputValue('#input'), 'new draft', 'new chat preserves filled draft');
  await page.getByText('Restore for review and retry', {exact: true}).click();
  assert.equal(await page.inputValue('#input'), 'new draft', 'restore never overwrites edits');
  await page.fill('#input', '');
  await page.getByRole('button', {name: 'Remove new.png'}).click();
  await page.getByText('Restore for review and retry', {exact: true}).click();
  assert.equal(await page.inputValue('#input'), 'outgoing');
  assert.equal(await page.inputValue('#mode'), 'web');
  assert.equal(await page.inputValue('#effort'), 'high');
  assert.deepEqual(await page.evaluate(() => requestMessages()), [], 'partial stays outside context');
  f.model(textModel); await focus(page);
  await page.waitForFunction(() => modelMetadata?.id === 'mlx-lm');
  assert.match(await page.locator('#attachments').innerText(), /Unsupported/);
  assert.equal(await page.locator('#send').isDisabled(), true);
  f.model(fullModel); await focus(page);
  await page.waitForFunction(() => modelMetadata?.id === 'max-plus');
  assert.deepEqual(await page.evaluate(() => attachments.map(x => x.name)), ['old.png']);
  f.respond(route => route.fulfill({contentType: 'text/event-stream', body: 'data: {"choices":[{"delta":{"content":"complete"}}]}\n\ndata: [DONE]\n\n'}));
  await page.click('#send'); await idle(page);
  assert.equal(f.posts.length, 2);
  assert.equal(await page.locator('#recovery section').count(), 0);
  assert.deepEqual(await page.evaluate(() => messages.map(x => x.role)), ['user', 'assistant']);
  assert.deepEqual(f.errors, []);
  await f.context.close();

  const g = await fixture(browser);
  // Pre-submit refresh detects a changed destination, retaining all draft input.
  g.model(textModel);
  await send(g.page, 'review model');
  assert.equal(g.posts.length, 0);
  assert.equal(await g.page.inputValue('#input'), 'review model');
  await g.page.click('#send'); await idle(g.page);
  assert.equal(g.posts.length, 1);
  // Quota failure is visible and does not erase the in-memory failed submission.
  await g.page.evaluate(() => { Storage.prototype.setItem = () => {throw new DOMException('full', 'QuotaExceededError');}; });
  g.respond(route => route.fulfill({status: 503, json: {error: {message: 'unavailable'}}}));
  await send(g.page, 'quota failure');
  assert.match(await g.page.locator('#storage-status').innerText(), /storage is full or unavailable/);
  assert.match(await g.page.locator('#recovery').innerText(), /quota failure/);
  assert.equal(await g.page.evaluate(() => failedSubmissions.length), 1);
  // Superseded refresh results never replace the newest metadata.
  await g.page.evaluate(async () => {
    let releaseOld;
    const fetchBefore = window.fetch;
    window.fetch = () => new Promise(resolve => { releaseOld = resolve; });
    const old = loadModel();
    window.fetch = async () => ({ok: true, json: async () => ({data: [{id: 'new', input_modalities: ['text'], reasoning: {thinks: null, efforts: []}}]})});
    await loadModel();
    releaseOld({ok: true, json: async () => ({data: [{id: 'stale', input_modalities: ['text'], reasoning: {thinks: null, efforts: []}}]})});
    await old;
    window.fetch = fetchBefore;
  });
  assert.equal(await g.page.evaluate(() => modelMetadata.id), 'new');
  assert.deepEqual(g.errors, []);
  await g.context.close();
  const h = await fixture(browser);
  // Abort is a recoverable unknown outcome, never an implicit repeat.
  let finishStopped;
  h.respond(route => new Promise(resolve => {finishStopped = () => resolve(route.fulfill({contentType: 'text/event-stream', body: 'data: [DONE]\n\n'}));}));
  await h.page.fill('#input', 'stop this tool action');
  await h.page.selectOption('#mode', 'web');
  await h.page.click('#send');
  await h.page.waitForFunction(() => Boolean(controller));
  await h.page.click('#send');
  await idle(h.page);
  await finishStopped();
  assert.match(await h.page.locator('#recovery').innerText(), /Stopped; outcome unknown/);
  await h.page.reload({waitUntil: 'networkidle'});
  assert.equal(h.posts.length, 1);
  assert.match(await h.page.locator('#recovery').innerText(), /stop this tool action/);
  // Missing and superseded metadata pause without changing the next draft.
  h.model(null);
  await send(h.page, 'metadata failure');
  assert.equal(h.posts.length, 1);
  assert.equal(await h.page.inputValue('#input'), 'metadata failure');
  assert.match(await h.page.locator('#model-status').innerText(), /metadata unavailable/);
  h.model(fullModel);
  await h.page.evaluate(() => loadModel());
  // A late file read cannot repopulate a new or cleared draft.
  await h.page.evaluate(async () => {
    window.originalReadFile = readFile;
    window.releaseFile = null;
    readFile = () => new Promise(resolve => {window.releaseFile = resolve;});
    window.pendingRead = addFiles([new File(['late'], 'late.png', {type: 'image/png'})]);
  });
  await h.page.getByRole('button', {name: 'Remove late.png'}).click();
  await h.page.fill('#input', '');
  await h.page.click('#new-chat');
  await h.page.evaluate(async () => {releaseFile('data:image/png;base64,bGF0ZQ=='); await pendingRead; readFile = originalReadFile;});
  assert.equal(await h.page.locator('#attachments > *').count(), 0);
  assert.equal(await h.page.inputValue('#input'), '');
  // Missing attachment data is visible on recovery rather than silently omitted.
  await h.page.evaluate(() => {
    failedSubmissions[0].attachments = [{name: 'missing.png', type: 'image/png', bytes: 3, url: null}];
    checkpoint();
  });
  await h.page.reload({waitUntil: 'networkidle'});
  assert.match(await h.page.locator('#recovery').innerText(), /missing.png \(unavailable/);
  // Legacy no-id metadata still works, without claiming runtime binding.
  h.model({input_modalities: ['text'], reasoning: {thinks: null, efforts: []}});
  await h.page.evaluate(() => {chosenEffort = ''; return loadModel();});
  h.respond(route => route.fulfill({contentType: 'text/event-stream', body: 'data: [DONE]\n\n'}));
  await send(h.page, 'legacy');
  assert.equal(h.posts.length, 2);
  assert.equal('model' in h.posts.at(-1), false);
  assert.equal('model_binding' in h.posts.at(-1), false);
  assert.deepEqual(h.errors, []);
  await h.context.close();
  const i = await fixture(browser);
  await send(i.page, 'first turn');
  const originalId = await i.page.evaluate(() => activeId);
  i.respond(route => route.fulfill({status: 503, json: {error: {message: 'failed second turn'}}}));
  await send(i.page, 'failed turn');
  i.respond(route => route.fulfill({contentType: 'text/event-stream', body: 'data: {"choices":[{"delta":{"content":"next answer"}}]}\n\ndata: [DONE]\n\n'}));
  await send(i.page, 'later turn');
  await i.page.getByText('Restore for review and retry', {exact: true}).click();
  assert.equal(await i.page.evaluate(() => activeId), null, 'older retry forks');
  assert.equal(await i.page.evaluate(() => messages.length), 2);
  await i.page.reload({waitUntil: 'networkidle'});
  assert.equal(await i.page.evaluate(() => messages.length), 2, 'restored context survives reload');
  assert.equal(await i.page.inputValue('#input'), 'failed turn');
  await i.page.click('#send'); await idle(i.page);
  assert.equal(await i.page.evaluate(id => conversations.find(x => x.id === id).messages.length, originalId), 4,
    'successful later turn survives retry');
  assert.equal(await i.page.evaluate(() => conversations.length), 2);
  // Keep a draft edited while metadata refresh is pending; do not submit it implicitly.
  await i.page.fill('#input', 'before refresh');
  await i.page.evaluate(() => {
    window.realFetch = fetch;
    window.fetch = () => new Promise(resolve => {window.finishMetadata = resolve;});
    window.pendingSend = complete();
  });
  await i.page.fill('#input', 'edited during refresh');
  await i.page.evaluate(async model => {
    finishMetadata({ok: true, json: async () => ({data: [model]})});
    await pendingSend;
    window.fetch = realFetch;
  }, fullModel);
  assert.equal(i.posts.length, 4);
  assert.equal(await i.page.inputValue('#input'), 'edited during refresh');
  // Unavailable effort cannot be silently downgraded or hidden without a way to change it.
  await i.page.selectOption('#effort', 'high');
  i.model({...textModel, reasoning: {thinks: null, efforts: []}});
  await i.page.evaluate(() => loadModel());
  assert.equal(await i.page.locator('#thinking').isVisible(), true);
  assert.equal(await i.page.inputValue('#effort'), 'high');
  await i.page.click('#send'); await idle(i.page);
  assert.equal(i.posts.length, 4);
  assert.match(await i.page.locator('#model-status').innerText(), /effort is unavailable/);
  await i.page.selectOption('#effort', '');
  await i.page.click('#send'); await idle(i.page);
  assert.equal(i.posts.length, 5);
  assert.equal(i.posts.at(-1).reasoning_effort, undefined);
  i.model({id: 'swift-heretic-max'});
  await i.page.evaluate(() => loadModel());
  assert.deepEqual(await i.page.evaluate(() => modelMetadata.input_modalities), ['text']);
  assert.equal(await i.page.locator('#thinking').isVisible(), false);
  await send(i.page, 'minimal host metadata');
  assert.equal(i.posts.length, 6);
  assert.equal(i.posts.at(-1).model, 'swift-heretic-max');
  assert.deepEqual(i.errors, []);
  await i.context.close();
  console.log('Web recovery fixtures passed · preserved drafts/files · incomplete stream · reload · explicit retry · metadata refresh · quota · stale responses');
}
async function live(browser) {
  const page = await browser.newPage({serviceWorkers: 'block'});
  await page.route('**/*', route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort());
  await page.goto(origin, {waitUntil: 'networkidle'});
  await page.selectOption('#mode', 'local');
  await page.selectOption('#effort', 'none');
  const received = page.waitForResponse(origin + '/v1/chat/completions', {timeout: 90000});
  await send(page, 'What is 814 multiplied by 27? Answer with the integer only.');
  const response = await received;
  const body = response.request().postDataJSON();
  assert.equal(body.mode, 'local');
  assert.equal(body.reasoning_effort, 'none');
  assert.equal(body.stream, true);
  assert.equal(response.status(), 200);
  assert.match(response.headers()['content-type'], /^text\/event-stream/);
  assert.match(await response.text(), /data: \[DONE\]\s*$/);
  assert.match((await page.locator('.message.assistant .content').last().innerText()).replaceAll(',', ''), /\b21978\b/);
  console.log('Live web smoke passed');
}
async function layout(browser) {
  const {context, page, errors} = await fixture(browser);
  try {
    for (const [width, height, colorScheme] of [[320, 568, 'light'], [390, 480, 'dark'], [1080, 720, 'dark']]) {
      await page.setViewportSize({width, height});
      await page.emulateMedia({colorScheme, reducedMotion: 'reduce'});
      await page.selectOption('#mode', width === 320 ? 'deep' : 'local');
      await page.fill('#input', 'Draft stays editable');
      if (process.env.WEB_CHAT_CAPTURE) {
        await page.screenshot({path: path.join(process.env.WEB_CHAT_CAPTURE, width + '.png')});
      }
      for (const selector of ['#input', '#mode-box', '#effort', '#send']) {
        const box = await page.locator(selector).boundingBox();
        assert.ok(box && box.x >= 0 && box.y >= 0 && box.x + box.width <= width + 1 &&
          box.y + box.height <= height + 1, selector + ' outside viewport at ' + width);
      }
      const button = await page.locator('#send').boundingBox();
      const icon = await page.locator('#send svg').boundingBox();
      assert.ok(Math.abs(button.x + button.width / 2 - icon.x - icon.width / 2) < 1);
      assert.ok(Math.abs(button.y + button.height / 2 - icon.y - icon.height / 2) < 1);
      assert.equal(await page.locator('#send path').isVisible(), true);
      assert.equal(await page.locator('#send rect').isVisible(), false);
      assert.equal(await page.locator('#input').inputValue(), 'Draft stays editable');
    }
    assert.deepEqual(errors, []);
  } finally { await context.close(); }
}
async function main() {
  const executablePath = process.env.WEB_CHAT_CHROMIUM || path.join(tools, 'chrome-headless-shell-mac-arm64/chrome-headless-shell');
  const browser = await chromium.launch({executablePath, headless: true, chromiumSandbox: true});
  try {
    if (process.argv.includes('--live')) await live(browser);
    else { await layout(browser); await checks(browser); }
  }
  finally { await browser.close(); }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
