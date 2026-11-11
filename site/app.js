// Vesper Setup: sets up a Vesper account from any browser.
//
// It signs in to the same account server as the app (Supabase, see
// docs/sync.md) and edits the account's one saved copy: profiles, each
// profile's addons and settings, and the TMDB and MDBList keys. Every device
// signed in to the account picks the change up at its next sync. Each change
// reads the newest copy first, so nothing a device sent meanwhile is lost.

const SYNC_URL = 'https://xafevntlmbnbzbawpcyl.supabase.co';
const SYNC_KEY = 'sb_publishable_pFtDq5qTJAjeYvbfwnRIgA_hl7BPlnG';
const SESSION = 'vesper.setup.session';
const PICKED = 'vesper.setup.profile';
const VESPER_CATALOG = 'vesper://catalog';

const $ = (s) => document.querySelector(s);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const nameKey = (n) => n.trim().toLowerCase();

let session = null;
let data = null;
let page = 'wizard';
let step = 1;
let picked = localStorage.getItem(PICKED);
let mode = 'have';
let firstChoice = null;
let streamChoice = 'paste';
const thisRun = [];
const skipped = new Set();
const stepDid = new Set();

// ── Account ────────────────────────────────────────────────────────

function head(token) {
  const h = { apikey: SYNC_KEY, 'Content-Type': 'application/json' };
  if (token) h.Authorization = `Bearer ${token}`;
  return h;
}

function plain(msg) {
  return ({
    'Invalid login credentials': 'That email and password do not match an account.',
    'Email not confirmed': 'Open the email the account server sent, confirm it, then sign in.',
    'User already registered': 'There is already an account with that email. Sign in instead.',
  })[msg] || msg;
}

async function auth(path, body) {
  let res;
  try {
    res = await fetch(`${SYNC_URL}/auth/v1/${path}`, { method: 'POST', headers: head(), body: JSON.stringify(body) });
  } catch {
    throw new Error('The account server could not be reached. Check the internet connection.');
  }
  const j = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(plain(j.msg || j.error_description || j.message || `The account server answered ${res.status}.`));
  return j;
}

function keep(j) {
  session = {
    user: j.user?.id || session?.user,
    email: j.user?.email || session?.email,
    access: j.access_token,
    refresh: j.refresh_token,
    until: Date.now() + (j.expires_in || 3600) * 1000,
  };
  localStorage.setItem(SESSION, JSON.stringify(session));
}

async function fresh() {
  if (!session) return null;
  if (session.until - Date.now() > 120000) return session;
  try {
    keep(await auth('token?grant_type=refresh_token', { refresh_token: session.refresh }));
    return session;
  } catch {
    signOut();
    return null;
  }
}

function signOut() {
  if (session?.access) fetch(`${SYNC_URL}/auth/v1/logout`, { method: 'POST', headers: head(session.access) }).catch(() => {});
  session = null;
  data = null;
  localStorage.removeItem(SESSION);
  show();
}

// ── The account's copy ─────────────────────────────────────────────

const emptyCopy = () => ({ v: 1, prefs: {}, sources: {}, profiles: {}, keys: {} });

async function load() {
  const s = await fresh();
  if (!s) throw new Error('Signed out.');
  const res = await fetch(`${SYNC_URL}/rest/v1/vesper_sync?select=data&user_id=eq.${s.user}`, { headers: head(s.access) });
  if (!res.ok) throw new Error(`Reading the account answered ${res.status}.`);
  const rows = await res.json();
  const d = rows[0]?.data;
  const copy = d && typeof d === 'object' ? d : emptyCopy();
  for (const k of ['prefs', 'sources', 'profiles', 'keys']) if (!copy[k] || typeof copy[k] !== 'object' || Array.isArray(copy[k])) copy[k] = {};
  return copy;
}

async function put(copy) {
  const s = await fresh();
  const res = await fetch(`${SYNC_URL}/rest/v1/vesper_sync?on_conflict=user_id`, {
    method: 'POST',
    headers: { ...head(s.access), Prefer: 'resolution=merge-duplicates,return=minimal' },
    body: JSON.stringify({ user_id: s.user, data: copy, device: 'web', updated_at: new Date().toISOString() }),
  });
  if (!res.ok) throw new Error(`Saving answered ${res.status}.`);
}

// Reads the newest copy, makes one change, and saves it.
async function change(what, fn) {
  try {
    const copy = await load();
    fn(copy);
    await put(copy);
    data = copy;
    thisRun.push(what);
    stepDid.add(step);
    skipped.delete(step);
    toast(`Saved. Your devices pick it up at their next sync.`);
  } catch (e) {
    toast(e.message, true);
  }
  render();
}

function profile(copy = data) {
  return picked ? copy?.profiles?.[picked] : null;
}

function ensureProfile(copy, key) {
  const p = copy.profiles[key];
  if (!p.addons || typeof p.addons !== 'object') p.addons = {};
  if (!p.tables || typeof p.tables !== 'object') p.tables = {};
  if (!p.tables.person_pref || typeof p.tables.person_pref !== 'object') p.tables.person_pref = {};
  return p;
}

// ── Addons ─────────────────────────────────────────────────────────

// As the app reads a pasted link (lib/core/addons/addon_client.dart).
function addonBase(pasted) {
  let s = pasted.trim();
  if (s.replace(/\/(manifest\.json)?$/i, '').toLowerCase() === VESPER_CATALOG) return VESPER_CATALOG;
  if (s.toLowerCase().startsWith('stremio://')) s = 'https://' + s.slice(10);
  let u;
  try {
    u = new URL(s);
  } catch {
    return null;
  }
  if (!/^https?:$/.test(u.protocol) || !u.hostname) return null;
  let path = u.pathname;
  if (path.toLowerCase().endsWith('/manifest.json')) path = path.slice(0, -'/manifest.json'.length);
  path = path.replace(/\/+$/, '');
  return `${u.protocol}//${u.host}${path}${u.search.length > 1 ? u.search : ''}`;
}

async function addonKey(base) {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(base));
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function manifestUrl(base) {
  const u = new URL(base);
  return `${u.origin}${u.pathname}/manifest.json${u.search}`;
}

const manifests = new Map();
async function manifestOf(link) {
  if (link === VESPER_CATALOG) return { name: 'Vesper Catalog', description: "Vesper's own lists, from TMDB", resources: ['catalog', 'meta'], logo: null };
  if (!manifests.has(link)) {
    manifests.set(link, fetch(manifestUrl(link)).then((r) => (r.ok ? r.json() : null)).catch(() => null));
  }
  return manifests.get(link);
}

function kinds(m) {
  const r = (m?.resources || []).map((x) => (typeof x === 'string' ? x : x?.name));
  const out = [];
  if (r.includes('stream')) out.push('streams');
  if (r.includes('catalog') || r.includes('meta')) out.push('metadata');
  if (r.includes('subtitles')) out.push('subtitles');
  return out.length ? out : ['other'];
}

async function addAddon(pasted, note) {
  const base = addonBase(pasted);
  if (!base) return toast('That is not an addon link. Paste the one that ends in manifest.json.', true);
  if (!picked) return toast('Pick a profile first.', true);
  const m = await manifestOf(base);
  if (!m && base !== VESPER_CATALOG) return toast('That link did not answer as an addon. Check it and try again.', true);
  const key = await addonKey(base);
  await change(`Added ${m?.name || 'an addon'}`, (copy) => {
    if (!copy.profiles[picked]) copy.profiles[picked] = { name: data.profiles[picked]?.name || picked, kids: false, avatar: null, locked: false };
    const p = ensureProfile(copy, picked);
    const pos = Math.max(0, ...Object.values(p.addons).map((a) => Number(a?.pos) || 0)) + 1;
    p.addons[key] = { link: base, pos, enabled: 1, added_at: Math.floor(Date.now() / 1000) };
  });
  if (note) note.value = '';
}

function removeAddon(key, name) {
  change(`Removed ${name}`, (copy) => {
    delete ensureProfile(copy, picked).addons[key];
  });
}

function setPersonPref(name, value, what) {
  change(what, (copy) => {
    ensureProfile(copy, picked).tables.person_pref[name] = { name, value };
  });
}

const personPref = (name) => profile()?.tables?.person_pref?.[name]?.value;

// ── Drawing ────────────────────────────────────────────────────────

function face(p, cls = '') {
  const colors = ['#3d7bd9', '#d9583d', '#3db88a', '#b04dd6', '#e0a93a', '#4db6d6', '#d64d7e', '#7a8c3d'];
  const name = p?.name || '?';
  let h = 0;
  for (const c of name) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  const url = typeof p?.avatar === 'string' && p.avatar.startsWith('http') ? p.avatar : null;
  return url
    ? `<span class="dot ${cls}" style="background-image:url('${esc(url)}')"></span>`
    : `<span class="dot ${cls}" style="background:${colors[h % colors.length]}">${esc(name[0]?.toUpperCase() || '?')}</span>`;
}

function toast(msg, bad) {
  const t = $('#toast');
  t.textContent = msg;
  t.style.borderColor = bad ? 'var(--bad)' : 'var(--line2)';
  t.classList.add('show');
  clearTimeout(toast.t);
  toast.t = setTimeout(() => t.classList.remove('show'), 3800);
}

async function sidePanel() {
  const p = profile();
  if (!p) return '';
  const groups = { streams: [], metadata: [], subtitles: [], other: [] };
  const list = Object.entries(p.addons || {}).sort((a, b) => (a[1].pos || 0) - (b[1].pos || 0));
  for (const [, a] of list) {
    const m = await manifestOf(a.link);
    for (const k of kinds(m)) groups[k].push(m || { name: a.link });
  }
  const it = (m) => `<div class="it">${m.logo ? `<img src="${esc(m.logo)}" alt="" onerror="this.replaceWith(Object.assign(document.createElement('span'),{className:'ph'}))">` : '<span class="ph"></span>'}${esc(m.name)}</div>`;
  const sec = (t, arr) => (arr.length ? `<h4>${t}</h4>${arr.map(it).join('')}` : '');
  const keys = data.keys || {};
  return `<aside class="side">
    <div class="who">${face(p)}<div><b>${esc(p.name)}</b><small>${esc(session.email)}</small></div></div>
    ${sec('Streams', groups.streams)}${sec('Metadata', groups.metadata)}${sec('Subtitles', groups.subtitles)}${sec('Other', groups.other)}
    ${list.length ? '' : '<h4>Addons</h4><div class="empty">None on this profile yet, or this profile has not been opened on a device since signing in.</div>'}
    <h4>API keys</h4>
    <div class="kv">TMDB <em class="${keys.tmdb ? 'ok' : ''}">${keys.tmdb ? 'set' : 'not set'}</em></div>
    <div class="kv">MDBList <em class="${keys.mdblist ? 'ok' : ''}">${keys.mdblist ? 'set' : 'not set'}</em></div>
    <h4>This visit</h4>
    ${thisRun.length ? thisRun.map((w) => `<div class="kv">${esc(w)}</div>`).join('') : '<div class="empty">Nothing saved yet</div>'}
  </aside>`;
}

const STEPS = ['Account & profile', 'API keys', 'Streams', 'Home screen', 'Done'];

function stepsBar() {
  return `<div class="steps">${STEPS.map((s, i) => {
    const n = i + 1;
    const cls = n === step ? 'on' : n < step ? 'done' : '';
    const mark = n < step ? (skipped.has(n) ? '–' : '✓') : n;
    return `<button class="step ${cls}" data-step="${n}"><i>${mark}</i>${s}${n < step && skipped.has(n) ? ' <small>· Skipped</small>' : ''}</button>`;
  }).join('')}<span class="count">Step ${step} of 5</span></div>`;
}

function whoBar() {
  const p = profile();
  if (!p) return `<div class="bar"><span class="who quiet">No profile picked yet</span><span class="quiet">Pick or create a profile to carry on.</span><button class="btn ghost small" data-go="next" disabled>Continue</button></div>`;
  return `<div class="bar"><span class="who">${face(p, 'sm')}<span>Setting up <b>${esc(p.name)}</b> on ${esc(session.email)}</span><button class="btn ghost small" data-act="exit">Exit setup</button></span>
    ${step > 1 ? '<button class="btn ghost small" data-go="back">Back</button>' : ''}
    ${step < 5 ? `<button class="btn ghost small" data-go="skip">${step === 1 || stepDid.has(step) ? 'Continue' : 'Skip this step'}</button>` : '<button class="btn small" data-act="finish">Finish</button>'}</div>`;
}

function stepOne() {
  const profiles = Object.entries(data.profiles || {});
  const cards = `<div class="choices">
    <button class="choice ${firstChoice === 'have' ? 'on' : ''}" data-first="have">
      <span class="tag">Welcome back</span><h3>I already use Vesper</h3>
      <p>Pick the profile you want set up.</p>
      <ul><li>Uses the profiles already on your account</li><li>Set up an existing profile, or add a fresh one</li><li>API keys, streams and Home come next</li></ul>
      <svg class="art" viewBox="0 0 32 32"><use href="#mark"/></svg>
    </button>
    <button class="choice teal ${firstChoice === 'new' ? 'on' : ''}" data-first="new">
      <span class="tag" style="color:var(--teal)">New to Vesper</span><h3>Start a new profile</h3>
      <p>Give it a name and set it up from scratch.</p>
      <ul><li>A name is all it takes</li><li>It appears on every device</li><li>Then straight on to its keys and addons</li></ul>
    </button></div>`;
  if (!firstChoice) return `<h2>Who are we setting up?</h2><p class="lead">Everything the wizard sets up goes to one profile.</p>${cards}`;
  if (firstChoice === 'new') {
    return `<h2>Name the new profile</h2><p class="lead">It shows up on your devices at their next sync.</p>
      <div class="row" style="max-width:520px"><input class="t" id="newName" maxlength="30" placeholder="e.g. Ana"><button class="btn" data-act="create">Create</button></div>
      <p style="margin-top:22px"><button class="btn ghost small" data-first="have">I'd rather pick an existing one</button></p>`;
  }
  return `<h2>Which profile are we setting up?</h2><p class="lead">Everything the wizard sets up goes to this one profile.</p>
    <select class="t" disabled><option>${esc(session.email)}</option></select>
    <div class="faces">${profiles.map(([k, p]) => `<button class="face ${k === picked ? 'on' : ''}" data-pick="${esc(k)}">${face(p)}${esc(p.name)}</button>`).join('')}
    <button class="face add" data-first="new"><span class="dot" style="background:var(--raised)">+</span>New profile</button></div>
    ${profiles.length ? '' : '<p class="lead" style="margin-top:18px">No profiles on this account yet. Sign in to Vesper on a device once, or make one here.</p>'}`;
}

function keyCard(id, title, about, link, linkName, how) {
  const set = !!data.keys?.[id];
  return `<div class="key"><div class="head"><b>${title}</b>${id === 'mdblist' ? '<span class="badge gold">Recommended</span>' : ''}${set ? '<span class="badge ok">Already on this account</span>' : ''}
    <a class="btn ghost small" href="${link}" target="_blank" rel="noopener">Get one · ${linkName}</a></div>
    <p>${about}</p>
    <details><summary>How to get it</summary><ol>${how.map((h) => `<li>${h}</li>`).join('')}</ol></details>
    <div class="row"><input class="t" id="key-${id}" placeholder="${set ? `Paste a new ${title} key to replace it` : `Paste your ${title} key`}" autocomplete="off"><button class="btn" data-key="${id}">Save</button></div>
    ${set ? `<p style="margin:10px 0 0;color:var(--text3)">Saved. <a href="#" data-unkey="${id}">Remove it</a></p>` : ''}</div>`;
}

function stepTwo() {
  return `<h2>Add your API keys</h2><p class="lead">All free, all optional. Skip any you don't want. They reach every device on this account.</p>
    ${keyCard('tmdb', 'TMDB', 'Better artwork, cast and descriptions, and what powers Vesper Catalog.', 'https://www.themoviedb.org/settings/api', 'themoviedb.org', ['Make a free account at themoviedb.org', 'Open Settings, API', 'Ask for a Developer key; any app name and site will do', 'Copy the "API Key" (the short one) and paste it here'])}
    ${keyCard('mdblist', 'MDBList', 'Ratings from IMDb, TMDB, Rotten Tomatoes, Metacritic, Letterboxd and Trakt on each title.', 'https://mdblist.com/preferences/', 'mdblist.com', ['Sign in at mdblist.com', 'Open Preferences', 'Copy the API key at the bottom and paste it here'])}`;
}

async function addonList(kind) {
  const p = profile();
  const rows = [];
  for (const [k, a] of Object.entries(p?.addons || {}).sort((x, y) => (x[1].pos || 0) - (y[1].pos || 0))) {
    const m = await manifestOf(a.link);
    if (kind && !kinds(m).includes(kind)) continue;
    rows.push(`<div class="addon">${m?.logo ? `<img src="${esc(m.logo)}" alt="">` : '<span class="ph"></span>'}<div class="nm"><b>${esc(m?.name || 'Addon')}</b><span>${esc(kinds(m).join(' · '))}${m ? '' : ' · did not answer'}</span></div><button class="x" title="Remove" data-remove="${esc(k)}" data-name="${esc(m?.name || 'an addon')}">×</button></div>`);
  }
  return rows.length ? `<div class="addons">${rows.join('')}</div>` : '<p class="lead" style="margin-top:14px">None yet.</p>';
}

async function stepThree() {
  const auto = personPref('watch.autoplay') || 'first';
  const opts = { first: 'First addon in my list', best: 'Best ready stream', last: 'Same as last time', off: 'Off, I pick' };
  return `<h2>Where should Vesper find things to play?</h2><p class="lead">Vesper needs a stream addon before it can play anything. Pick one way to set it up.</p>
    <div class="choices">
      <button class="choice ${streamChoice === 'paste' ? 'on' : ''}" data-stream="paste"><h3>I have an addon link</h3><p>Paste any stream addon you already set up: AIOStreams, Torrentio, Comet and the rest.</p></button>
      <button class="choice teal ${streamChoice === 'guide' ? 'on' : ''}" data-stream="guide"><h3>Help me pick one</h3><p>Open a well-known addon's own setup page, make your link there, and paste it back here.</p></button>
    </div>
    ${streamChoice === 'guide' ? `<div class="addons" style="margin-top:18px">
      <a class="addon" href="https://aiostreams.elfhosted.com/stremio/configure" target="_blank" rel="noopener"><span class="ph"></span><div class="nm"><b>AIOStreams <span class="badge gold">Recommended</span></b><span>Your debrid key lives here; it finds, filters and sorts everything into one list</span></div></a>
      <a class="addon" href="https://torrentio.strem.fun/configure" target="_blank" rel="noopener"><span class="ph"></span><div class="nm"><b>Torrentio</b><span>The classic, with any debrid service</span></div></a>
      <a class="addon" href="https://comet.elfhosted.com/configure" target="_blank" rel="noopener"><span class="ph"></span><div class="nm"><b>Comet</b><span>Fast, debrid only</span></div></a>
    </div>` : ''}
    <h3 style="font:600 20px var(--serif);margin:26px 0 10px">Paste an addon link</h3>
    <div class="row"><input class="t" id="addStream" placeholder="https://…/manifest.json"><button class="btn" data-add="addStream">Add</button></div>
    <h3 style="font:600 20px var(--serif);margin:26px 0 0">Stream addons on this profile</h3>
    ${await addonList('streams')}
    <h3 style="font:600 20px var(--serif);margin:26px 0 10px">When you press Play</h3>
    <select class="t" id="autoplay">${Object.entries(opts).map(([k, v]) => `<option value="${k}" ${k === auto ? 'selected' : ''}>${v}</option>`).join('')}</select>`;
}

async function stepFour() {
  const soon = personPref('watch.hide_soon') === '1';
  return `<h2>How should Home look?</h2><p class="lead">Optional: a new profile already shows Vesper Catalog's own rows.</p>
    <div class="choices">
      <button class="choice" data-add-link="${VESPER_CATALOG}"><h3>Use Vesper's catalogs</h3><p>Trending, popular, streaming services and what is new, from TMDB. Nothing to set up.</p></button>
      <button class="choice teal" data-focus="addMeta"><h3>Use other sources</h3><p>Set up AIOMetadata, Bingecat, Cinemeta and others on their own sites, and paste the links back.</p></button>
    </div>
    <h3 style="font:600 20px var(--serif);margin:26px 0 10px">Paste a catalog addon link</h3>
    <div class="row"><input class="t" id="addMeta" placeholder="https://…/manifest.json"><button class="btn" data-add="addMeta">Add</button></div>
    <h3 style="font:600 20px var(--serif);margin:26px 0 0">Catalog addons on this profile</h3>
    ${await addonList('metadata')}
    <div class="key" style="margin-top:22px"><div class="head"><b>Hide films not out yet</b><button class="btn ${soon ? '' : 'ghost'} small" data-soon="${soon ? '0' : '1'}">${soon ? 'On' : 'Off'}</button></div>
    <p>Films whose poster says Coming soon or Coming to cinemas leave Home.</p></div>
    <p class="lead">Rows are put in order and hidden on Home itself, with Customize, on a device.</p>`;
}

function stepFive() {
  const p = profile();
  return `<h2>That's the setup done.</h2><p class="lead">Here's what was saved, and what to do next.</p>
    <h3 style="font:600 20px var(--serif)">What the wizard did</h3>
    <div class="summary">${thisRun.length ? thisRun.map((w) => `<div><b>✓</b> ${esc(w)}</div>`).join('') : `<div>Nothing was saved to ${esc(p?.name || 'this profile')}: every step was skipped.</div>`}</div>
    <h3 style="font:600 20px var(--serif)">Worth doing next</h3>
    <ul class="next">
      <li>Open <b>Vesper</b> on your device and sign in with this account in Settings, You, Account: everything loads at its next sync.</li>
      <li>Open <b>${esc(p?.name || 'the profile')}</b> on the device, so its addons come in.</li>
      <li>Arrange Home's rows with <b>Customize</b>, on Home itself.</li>
    </ul>`;
}

async function wizard() {
  let body = '';
  if (step === 1) body = stepOne();
  else if (!profile()) {
    step = 1;
    body = stepOne();
  } else if (step === 2) body = stepTwo();
  else if (step === 3) body = await stepThree();
  else if (step === 4) body = await stepFour();
  else body = stepFive();
  return `<div class="eyebrow">Setup wizard</div><h1>A working Vesper, start to finish.</h1><p class="lead">Five steps. Everything is saved straight to the profile you pick.</p>
    ${stepsBar()}${whoBar()}<div class="cols"><section class="pane">${body}</section>${await sidePanel()}</div>`;
}

async function profilesPage() {
  const list = Object.entries(data.profiles || {});
  return `<div class="eyebrow">Profiles</div><h1>Everyone on this account.</h1><p class="lead">Profiles made here appear on every device at its next sync.</p>
    <div class="cols"><section class="pane"><div class="faces">${list.map(([k, p]) => `<button class="face ${k === picked ? 'on' : ''}" data-pick="${esc(k)}">${face(p)}${esc(p.name)}${p.kids ? '<small class="badge">Kids</small>' : ''}</button>`).join('')}</div>
    <h3 style="font:600 20px var(--serif);margin:28px 0 10px">Add a profile</h3>
    <div class="row" style="max-width:520px"><input class="t" id="newName" maxlength="30" placeholder="Name"><button class="btn" data-act="create">Create</button></div></section>${await sidePanel()}</div>`;
}

async function addonsPage() {
  if (!profile()) return `<div class="eyebrow">Addons</div><h1>Pick a profile first.</h1><p class="lead">Addons belong to one profile. <a href="#" data-page-link="profiles">Choose one</a>.</p>`;
  return `<div class="eyebrow">Addons</div><h1>${esc(profile().name)}'s addons.</h1><p class="lead">Streams, catalogs and subtitles, in the order Vesper uses them.</p>
    <div class="cols"><section class="pane"><div class="row"><input class="t" id="addAny" placeholder="Paste any addon link: https://…/manifest.json"><button class="btn" data-add="addAny">Add</button></div>
    ${await addonList(null)}</section>${await sidePanel()}</div>`;
}

async function keysPage() {
  return `<div class="eyebrow">API keys</div><h1>Keys for the whole account.</h1><p class="lead">Every device and profile on this account uses them.</p><section class="pane" style="max-width:860px">${stepTwo()}</section>`;
}

function accountPage() {
  return `<div class="eyebrow">Account</div><h1>Your Vesper account.</h1>
    <section class="pane" style="max-width:640px;min-height:0"><div class="kv" style="display:flex;justify-content:space-between;padding:6px 0"><span style="color:var(--text2)">Status</span><b style="color:var(--gold)">Signed in</b></div>
    <div class="kv" style="display:flex;justify-content:space-between;padding:6px 0"><span style="color:var(--text2)">Email</span><b>${esc(session.email)}</b></div>
    <button class="btn wide" data-act="signout">Sign out</button></section>`;
}

const CRUMBS = { wizard: 'Setup wizard', profiles: 'Profiles', addons: 'Addons', keys: 'API keys', account: 'Account' };

async function render() {
  if (!session || !data) return;
  document.querySelectorAll('.rail [data-page]').forEach((b) => b.classList.toggle('on', b.dataset.page === page));
  $('#crumb').textContent = CRUMBS[page];
  $('#me').textContent = (session.email || '?')[0].toUpperCase();
  const html = page === 'wizard' ? await wizard() : page === 'profiles' ? await profilesPage() : page === 'addons' ? await addonsPage() : page === 'keys' ? await keysPage() : accountPage();
  $('#main').innerHTML = html;
}

async function show() {
  const signedIn = !!session;
  $('#landing').classList.toggle('hidden', signedIn);
  $('#app').classList.toggle('hidden', !signedIn);
  if (!signedIn) return;
  $('#main').innerHTML = '<p class="lead">Loading your account…</p>';
  try {
    data = await load();
    if (picked && !data.profiles[picked]) picked = null;
    render();
  } catch (e) {
    $('#main').innerHTML = `<p class="note bad">${esc(e.message)}</p>`;
  }
}

// ── What a click does ──────────────────────────────────────────────

async function createProfile() {
  const name = ($('#newName')?.value || '').trim();
  if (!name) return toast('Give the profile a name.', true);
  const key = nameKey(name);
  if (data.profiles[key]) return toast('There is already a profile with that name.', true);
  await change(`Made the profile ${name}`, (copy) => {
    copy.profiles[key] = { name, kids: false, avatar: null, locked: false, tables: {}, addons: {} };
  });
  picked = key;
  localStorage.setItem(PICKED, key);
  firstChoice = 'have';
  render();
}

async function saveKey(id) {
  const v = ($(`#key-${id}`)?.value || '').trim();
  if (!v) return toast('Paste the key first.', true);
  if (id === 'tmdb') {
    const ok = await fetch(`https://api.themoviedb.org/3/configuration?api_key=${encodeURIComponent(v)}`).then((r) => r.ok).catch(() => true);
    if (!ok) return toast('TMDB did not accept that key.', true);
  }
  await change(`Saved the ${id === 'tmdb' ? 'TMDB' : 'MDBList'} key`, (copy) => {
    copy.keys[id] = v;
  });
}

document.addEventListener('click', async (e) => {
  const t = e.target.closest('button, a');
  if (!t) return;
  const d = t.dataset;
  if (d.page) {
    page = d.page;
    return render();
  }
  if (d.pageLink) {
    e.preventDefault();
    page = d.pageLink;
    return render();
  }
  if (t.id === 'me') {
    page = 'account';
    return render();
  }
  if (d.step) {
    const n = Number(d.step);
    if (n === 1 || profile()) step = n;
    return render();
  }
  if (d.first) {
    firstChoice = d.first;
    return render();
  }
  if (d.pick) {
    picked = d.pick;
    localStorage.setItem(PICKED, picked);
    return render();
  }
  if (d.go === 'back') step = Math.max(1, step - 1);
  if (d.go === 'skip' || d.go === 'next') {
    if (!profile()) return toast('Pick or create a profile first.', true);
    if (step > 1 && !stepDid.has(step)) skipped.add(step);
    step = Math.min(5, step + 1);
  }
  if (d.go) return render();
  if (d.stream) {
    streamChoice = d.stream;
    return render();
  }
  if (d.add) return addAddon($(`#${d.add}`)?.value || '', $(`#${d.add}`));
  if (d.addLink) return addAddon(d.addLink);
  if (d.focus) return $(`#${d.focus}`)?.focus();
  if (d.remove) return removeAddon(d.remove, d.name);
  if (d.key) return saveKey(d.key);
  if (d.unkey) {
    e.preventDefault();
    return change(`Removed the ${d.unkey === 'tmdb' ? 'TMDB' : 'MDBList'} key`, (copy) => {
      delete copy.keys[d.unkey];
    });
  }
  if (d.soon) return setPersonPref('watch.hide_soon', d.soon, d.soon === '1' ? 'Hiding films not out yet' : 'Showing films not out yet');
  if (d.act === 'create') return createProfile();
  if (d.act === 'exit') {
    step = 1;
    firstChoice = null;
    return render();
  }
  if (d.act === 'finish') {
    page = 'profiles';
    step = 1;
    toast('All set. Open Vesper on your devices.');
    return render();
  }
  if (d.act === 'signout') return signOut();
});

document.addEventListener('change', (e) => {
  if (e.target.id === 'autoplay') {
    const label = e.target.selectedOptions[0].textContent;
    setPersonPref('watch.autoplay', e.target.value, `Play does: ${label}`);
  }
});

document.addEventListener('keydown', (e) => {
  if (e.key !== 'Enter' || !e.target.matches?.('input.t')) return;
  const id = e.target.id;
  if (id === 'newName') createProfile();
  else if (id.startsWith('key-')) saveKey(id.slice(4));
  else if (id === 'addStream' || id === 'addMeta' || id === 'addAny') addAddon(e.target.value, e.target);
});

// ── Signing in ─────────────────────────────────────────────────────

function setMode(m) {
  mode = m;
  $('#tabNew').classList.toggle('on', m === 'new');
  $('#tabHave').classList.toggle('on', m === 'have');
  $('#signinBtn').textContent = m === 'new' ? 'Create my account' : 'Sign in';
  $('#password').autocomplete = m === 'new' ? 'new-password' : 'current-password';
  $('#signinNote').textContent = '';
}

$('#tabNew').onclick = () => setMode('new');
$('#tabHave').onclick = () => setMode('have');
$('#signinForm').onsubmit = async (e) => {
  e.preventDefault();
  const note = $('#signinNote');
  const btn = $('#signinBtn');
  note.className = 'note';
  note.textContent = '';
  btn.disabled = true;
  try {
    const body = { email: $('#email').value.trim(), password: $('#password').value };
    const j = await auth(mode === 'new' ? 'signup' : 'token?grant_type=password', body);
    if (!j.access_token) {
      note.textContent = 'Account made. Open the email the account server sent to confirm it, then sign in.';
    } else {
      keep(j);
      $('#password').value = '';
      await show();
    }
  } catch (err) {
    note.className = 'note bad';
    note.textContent = err.message;
  } finally {
    btn.disabled = false;
  }
};

try {
  session = JSON.parse(localStorage.getItem(SESSION) || 'null');
} catch {
  session = null;
}
show();
