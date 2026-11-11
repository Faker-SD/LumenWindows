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

// ── More state ─────────────────────────────────────────────────────

const AVATARS = [
  ...Array.from({ length: 12 }, (_, i) => `lorelei_${i + 1}`),
  ...Array.from({ length: 12 }, (_, i) => `notionists_${i + 1}`),
  ...Array.from({ length: 8 }, (_, i) => `openpeeps_${i + 1}`),
  ...Array.from({ length: 8 }, (_, i) => `pixelart_${i + 1}`),
  ...Array.from({ length: 4 }, (_, i) => `bottts_${i + 1}`),
  ...Array.from({ length: 4 }, (_, i) => `thumbs_${i + 1}`),
];
let profTab = 'addons';
let setTab = 'look';
let wide = false;
let narrowRail = localStorage.getItem('vesper.setup.rail') === 'narrow';
let light = localStorage.getItem('vesper.setup.theme') === 'light';
document.documentElement.classList.toggle('light', light);
let pickingPicture = false;
const desk = { from: null, to: new Set(), what: new Set(['addons', 'settings']), mode: 'merge', preview: null };

// ── Drawing helpers ────────────────────────────────────────────────

function face(p, cls = '') {
  const colors = ['#3d7bd9', '#d9583d', '#3db88a', '#b04dd6', '#e0a93a', '#4db6d6', '#d64d7e', '#7a8c3d'];
  const name = p?.name || '?';
  let h = 0;
  for (const c of name) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  const a = typeof p?.avatar === 'string' ? p.avatar : null;
  const url = a?.startsWith('http') ? a : a && AVATARS.includes(a) ? `avatars/${a}.png` : null;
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

const logoOf = (m) => (m?.logo ? `<img src="${esc(m.logo)}" alt="" onerror="this.replaceWith(Object.assign(document.createElement('span'),{className:'ph'}))">` : '<span class="ph"></span>');
const hostOf = (link) => {
  if (link === VESPER_CATALOG) return 'built into Vesper';
  try {
    return new URL(link).host;
  } catch {
    return '';
  }
};
const rows = (p, t) => Object.entries(p?.tables?.[t] || {});
const mins = (ms) => `${Math.round((Number(ms) || 0) / 60000)}m`;
const done = (r) => (Number(r.len_ms) || 0) > 0 && (Number(r.pos_ms) || 0) / Number(r.len_ms) >= 0.92;

async function sidePanel() {
  const p = profile();
  if (!p) return '';
  const groups = { streams: [], metadata: [], subtitles: [], other: [] };
  const list = Object.entries(p.addons || {}).sort((a, b) => (a[1].pos || 0) - (b[1].pos || 0));
  for (const [, a] of list) {
    const m = await manifestOf(a.link);
    for (const k of kinds(m)) groups[k].push(m || { name: a.link });
  }
  const it = (m) => `<div class="it">${logoOf(m)}${esc(m.name)}</div>`;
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

// ── The setup wizard ───────────────────────────────────────────────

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
  const tail = step < 5
    ? `<button class="btn ghost small" data-go="skip">${step === 1 || stepDid.has(step) ? 'Continue' : 'Skip this step'}</button>`
    : `<span class="quiet">${thisRun.length ? '' : `Nothing was saved to ${esc(p.name)}.`}</span><button class="btn small" data-act="finish">Finish</button>`;
  return `<div class="bar"><span class="who">${face(p, 'sm')}<span>Setting up <b>${esc(p.name)}</b> on ${esc(session.email)}</span><button class="btn ghost small" data-act="exit">Exit setup</button></span>
    ${step > 1 && step < 5 ? '<button class="btn ghost small" data-go="back">Back</button>' : ''}${tail}</div>`;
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
    ${facesRow(profiles, true)}
    ${profiles.length ? '' : '<p class="lead" style="margin-top:18px">No profiles on this account yet. Sign in to Vesper on a device once, or make one here.</p>'}`;
}

function facesRow(profiles, withNew) {
  return `<div class="faces">${profiles.map(([k, p]) => `<button class="face ${k === picked ? 'on' : ''}" data-pick="${esc(k)}">${face(p)}${esc(p.name)}${p.kids ? '<small class="badge">Kids</small>' : ''}</button>`).join('')}
    ${withNew ? '<button class="face add" data-first="new" data-page-to="wizard"><span class="dot" style="background:var(--raised)">+</span>New profile</button>' : ''}</div>`;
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
  const out = [];
  for (const [k, a] of Object.entries(p?.addons || {}).sort((x, y) => (x[1].pos || 0) - (y[1].pos || 0))) {
    const m = await manifestOf(a.link);
    if (kind && !kinds(m).includes(kind)) continue;
    out.push(`<div class="addon">${logoOf(m)}<div class="nm"><b>${esc(m?.name || 'Addon')}</b><span>${esc(kinds(m).join(' · '))}${m ? '' : ' · did not answer'}</span></div><button class="x" title="Remove" data-remove="${esc(k)}" data-name="${esc(m?.name || 'an addon')}">×</button></div>`);
  }
  return out.length ? `<div class="addons">${out.join('')}</div>` : '<p class="lead" style="margin-top:14px">None yet.</p>';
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
    <h3 class="h3">Paste an addon link</h3>
    <div class="row"><input class="t" id="addStream" placeholder="https://…/manifest.json"><button class="btn" data-add="addStream">Add</button></div>
    <h3 class="h3">Stream addons on this profile</h3>
    ${await addonList('streams')}
    <h3 class="h3">When you press Play</h3>
    <select class="t" data-pref="watch.autoplay">${Object.entries(opts).map(([k, v]) => `<option value="${k}" ${k === auto ? 'selected' : ''}>${v}</option>`).join('')}</select>`;
}

async function stepFour() {
  const soon = personPref('watch.hide_soon') === '1';
  return `<h2>How should Home look?</h2><p class="lead">Optional: a new profile already shows Vesper Catalog's own rows.</p>
    <div class="choices">
      <button class="choice" data-add-link="${VESPER_CATALOG}"><h3>Use Vesper's catalogs</h3><p>Trending, popular, streaming services and what is new, from TMDB. Nothing to set up.</p></button>
      <button class="choice teal" data-focus="addMeta"><h3>Use other sources</h3><p>Set up AIOMetadata, Bingecat, Cinemeta and others on their own sites, and paste the links back.</p></button>
    </div>
    <h3 class="h3">Paste a catalog addon link</h3>
    <div class="row"><input class="t" id="addMeta" placeholder="https://…/manifest.json"><button class="btn" data-add="addMeta">Add</button></div>
    <h3 class="h3">Catalog addons on this profile</h3>
    ${await addonList('metadata')}
    <div class="key" style="margin-top:22px"><div class="head"><b>Hide films not out yet</b>${toggle('watch.hide_soon', soon)}</div>
    <p>Films whose poster says Coming soon or Coming to cinemas leave Home.</p></div>
    <p class="lead">Rows are put in order and hidden on Home itself, with Customize, on a device.</p>`;
}

function stepFive() {
  const p = profile();
  return `<h2>That's the setup done.</h2><p class="lead">Here's what was saved, and what to do next.</p>
    <h3 class="h3">What the wizard did</h3>
    <div class="summary">${thisRun.length ? thisRun.map((w) => `<div><b>✓</b> ${esc(w)}</div>`).join('') : `<div>Nothing was saved to ${esc(p?.name || 'this profile')}: every step was skipped.</div>`}</div>
    <h3 class="h3">Worth doing next</h3>
    <ul class="next">
      <li>Open <b>Vesper</b> on your device and sign in with this account in Settings, You, Account: everything loads at its next sync.</li>
      <li>Use <b>Sync desk</b> to copy this profile onto your other profiles instead of doing all this again.</li>
      <li>See it all on <b>Home</b>, and fine-tune it on <b>Profile</b>.</li>
    </ul>`;
}

async function wizard() {
  let body;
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

// ── Home: what each catalog addon shows ───────────────────────────

const catalogs = new Map();
async function catalogOf(link, c) {
  const key = `${link}|${c.type}|${c.id}`;
  if (!catalogs.has(key)) {
    const u = new URL(link);
    const url = `${u.origin}${u.pathname}/catalog/${encodeURIComponent(c.type)}/${encodeURIComponent(c.id)}.json${u.search}`;
    catalogs.set(key, fetch(url).then((r) => (r.ok ? r.json() : null)).then((j) => (Array.isArray(j?.metas) ? j.metas.slice(0, 20) : [])).catch(() => []));
  }
  return catalogs.get(key);
}

async function homePage() {
  const p = profile();
  if (!p) return pickFirst('Home');
  const lists = [];
  for (const [, a] of Object.entries(p.addons || {}).sort((x, y) => (x[1].pos || 0) - (y[1].pos || 0))) {
    if (a.enabled === 0) continue;
    if (a.link === VESPER_CATALOG) {
      lists.push({ name: 'Vesper Catalog', addon: 'Vesper', note: 'Trending, popular, streaming services and more: these rows are made inside the app, so they show there.' });
      continue;
    }
    const m = await manifestOf(a.link);
    for (const c of m?.catalogs || []) {
      const required = (c.extra || []).some((e) => e.isRequired) || (c.extraRequired || []).length;
      if (required) continue;
      lists.push({ name: c.name || c.type, addon: m.name, link: a.link, c });
      if (lists.length >= 14) break;
    }
  }
  const strips = await Promise.all(lists.map(async (l) => {
    if (!l.c) return `<div class="shelf"><div class="shelf-h"><b>${esc(l.name)}</b><span>${esc(l.addon)}</span></div><p class="lead">${esc(l.note)}</p></div>`;
    const metas = await catalogOf(l.link, l.c);
    if (!metas.length) return '';
    return `<div class="shelf"><div class="shelf-h"><b>${esc(l.name)}</b><span>${esc(l.addon)}</span></div><div class="posters">${metas.map((m) => `<div class="poster"><div class="pimg" style="${m.poster ? `background-image:url('${esc(m.poster)}')` : ''}">${m.poster ? '' : esc(m.name)}</div><b>${esc(m.name)}</b><span>${esc(m.releaseInfo || m.year || '')}</span></div>`).join('')}</div></div>`;
  }));
  return `<div class="eyebrow">Home</div><h1>${esc(p.name)}'s Home.</h1><p class="lead">The lists ${esc(p.name)}'s addons give, as Home shows them. Arrange and hide them with Customize, on a device.</p>
    <section class="pane wide"><div class="bar" style="margin-bottom:22px"><span class="who">${face(p, 'sm')}<b>${esc(p.name)}</b></span><button class="btn small" data-page-link="profile">Edit</button></div>
    ${strips.join('') || '<p class="lead">No catalog addon on this profile yet. Add one on Profile, or in the setup wizard.</p>'}</section>`;
}

function pickFirst(what) {
  const profiles = Object.entries(data.profiles || {});
  return `<div class="eyebrow">${what}</div><h1>Pick a profile first.</h1><p class="lead">Choose whose ${what.toLowerCase()} to open.</p><section class="pane" style="min-height:0">${facesRow(profiles, false)}</section>`;
}

// ── Profile ────────────────────────────────────────────────────────

function toggle(name, on, extra = '') {
  return `<button class="sw ${on ? 'on' : ''}" data-pref="${name}" data-val="${on ? '0' : '1'}" ${extra} title="${on ? 'On' : 'Off'}"><i></i></button>`;
}

function pills(name, value, options) {
  return `<div class="pills">${Object.entries(options).map(([k, v]) => `<button class="pill ${String(k) === String(value) ? 'on' : ''}" data-pref="${name}" data-val="${esc(k)}">${esc(v)}</button>`).join('')}</div>`;
}

function setRow(title, about, control) {
  return `<div class="set"><div><b>${title}</b>${about ? `<span>${about}</span>` : ''}</div><div class="ctl">${control}</div></div>`;
}

function lookOf() {
  try {
    return JSON.parse(personPref('watch.look') || '{}') || {};
  } catch {
    return {};
  }
}

function lookPills(field, value, options) {
  return `<div class="pills">${Object.entries(options).map(([k, v]) => `<button class="pill ${String(k) === String(value) ? 'on' : ''}" data-look="${field}" data-val="${esc(k)}">${v}</button>`).join('')}</div>`;
}

function settingsTab() {
  const look = lookOf();
  const pp = (n) => personPref(n);
  const tabs = { look: 'Appearance', play: 'Playback', sources: 'Sources' };
  let body = '';
  if (setTab === 'look') {
    const accents = { white: '#f5f5f5', crimson: '#e53935', ocean: '#1e88e5', violet: '#8e24aa', emerald: '#43a047', amber: '#fb8c00', rose: '#d81b60' };
    body = setRow('Accent', 'Play buttons, focus and the app tile', `<div class="pills">${Object.entries(accents).map(([k, c]) => `<button class="pill ${(look.accent || 'white') === k ? 'on' : ''}" data-look="accent" data-val="${k}"><i class="swatch" style="background:${c}"></i>${k[0].toUpperCase() + k.slice(1)}</button>`).join('')}</div>`)
      + setRow('Pure black', 'Best on OLED screens', `<button class="sw ${look.black ? 'on' : ''}" data-look="black" data-val="${look.black ? 'false' : 'true'}"><i></i></button>`)
      + setRow('Home banner', 'The big title at the top of Home', lookPills('banner', look.banner || 'changes', { changes: 'Changes', still: 'Still', off: 'Off' }))
      + setRow('Poster size', '', lookPills('posters', look.posters || 'medium', { small: 'Small', medium: 'Medium', large: 'Large' }))
      + setRow('Names under posters', '', `<button class="sw ${look.names !== false ? 'on' : ''}" data-look="names" data-val="${look.names !== false ? 'false' : 'true'}"><i></i></button>`)
      + setRow('Corners', '', lookPills('corners', look.corners || 'round', { square: 'Square', soft: 'Soft', round: 'Round' }))
      + setRow('Hide films not out yet', 'Films whose poster says Coming soon or Coming to cinemas leave Home', toggle('watch.hide_soon', pp('watch.hide_soon') === '1'));
  } else if (setTab === 'play') {
    body = setRow('Autoplay', 'What Play does', pills('watch.autoplay', pp('watch.autoplay') || 'first', { first: 'First addon in my list', best: 'Best ready stream', last: 'Same as last time', off: 'Off, I pick' }))
      + setRow('Clicking a film', 'Open its page, or play it straight away', pills('watch.click', pp('watch.click') === 'play' ? 'play' : 'page', { page: 'Open its page', play: 'Play it' }))
      + setRow('Best quality up to', 'Autoplay never picks sharper than this', pills('watch.auto.max', ['1080', '720'].includes(pp('watch.auto.max')) ? pp('watch.auto.max') : '2160', { 2160: '4K', 1080: '1080p', 720: '720p' }))
      + setRow('Prefer audio language', 'Read from what each stream says about itself', pills('watch.auto.language', pp('watch.auto.language') || '', { '': 'Any', English: 'English', Spanish: 'Spanish', French: 'French', German: 'German', Italian: 'Italian', Portuguese: 'Portuguese', Japanese: 'Japanese' }))
      + setRow('Prefer smaller files', 'Of the same quality, the smaller file first', toggle('watch.auto.smaller', pp('watch.auto.smaller') === '1'))
      + setRow('Continue watching after', 'How far in a title goes on Continue watching', pills('watch.keep_from', pp('watch.keep_from') || '30', { 10: '10 s', 30: '30 s', 60: '1 min', 120: '2 min', 300: '5 min' }));
  } else {
    body = setRow('Most of each quality, per addon', 'Say 3 keeps three 4K, three 1080p and three 720p from each addon', pills('watch.trim.per', pp('watch.trim.per') || '0', { 0: 'All', 1: '1', 2: '2', 3: '3', 5: '5', 10: '10' }))
      + setRow('Smallest file', 'Leaves out files under this size', pills('watch.trim.min', pp('watch.trim.min') || '0', { 0: 'No limit', 0.5: '0.5 GB', 1: '1 GB', 2: '2 GB' }))
      + setRow('Biggest file', 'Leaves out files over this size', pills('watch.trim.max', pp('watch.trim.max') || '0', { 0: 'No limit', 5: '5 GB', 10: '10 GB', 20: '20 GB', 40: '40 GB' }))
      + setRow('Skip CAM and screener copies', 'Copies filmed in a cinema, or sent out early', toggle('watch.auto.nocam', pp('watch.auto.nocam') !== '0'))
      + setRow('Only ready streams', 'Cached on your debrid service, or direct links', toggle('watch.trim.cached', pp('watch.trim.cached') === '1'))
      + setRow('Leave out HEVC (x265)', 'For screens or computers that stutter on it', toggle('watch.trim.hevc', pp('watch.trim.hevc') === '1'))
      + setRow('Leave out Dolby Vision', 'Its colors look wrong on screens without it', toggle('watch.trim.dv', pp('watch.trim.dv') === '1'))
      + setRow('Most subtitles of each language', 'Say 3 lists three Spanish, three English and so on', pills('watch.sub_most', pp('watch.sub_most') || '0', { 0: 'All', 1: '1', 2: '2', 3: '3', 5: '5', 10: '10' }));
  }
  return `<div class="subtabs">${Object.entries(tabs).map(([k, v]) => `<button class="${k === setTab ? 'on' : ''}" data-settab="${k}">${v}</button>`).join('')}</div>${body}`;
}

async function addonsTab() {
  const p = profile();
  const list = Object.entries(p.addons || {}).sort((x, y) => (x[1].pos || 0) - (y[1].pos || 0));
  const out = [];
  for (const [i, [k, a]] of list.entries()) {
    const m = await manifestOf(a.link);
    const configurable = a.link !== VESPER_CATALOG && (m?.behaviorHints?.configurable || m?.behaviorHints?.configurationRequired);
    out.push(`<div class="addon" draggable="true" data-drag="${esc(k)}">
      <span class="grip" title="Drag to reorder">⠿</span>
      <button class="sw ${a.enabled === 0 ? '' : 'on'}" data-enable="${esc(k)}" title="${a.enabled === 0 ? 'Off' : 'On'}"><i></i></button>
      ${logoOf(m)}<div class="nm"><b>${esc(m?.name || 'Addon')}</b><span>${esc(hostOf(a.link))}</span></div>
      <button class="mv" data-move="${esc(k)}" data-by="-1" ${i === 0 ? 'disabled' : ''} title="Move up">↑</button>
      <button class="mv" data-move="${esc(k)}" data-by="1" ${i === list.length - 1 ? 'disabled' : ''} title="Move down">↓</button>
      ${configurable ? `<a class="btn ghost small" href="${esc(a.link.replace(/(\?.*)?$/, '/configure$1'))}" target="_blank" rel="noopener">Configure</a>` : ''}
      <button class="x" title="Remove" data-remove="${esc(k)}" data-name="${esc(m?.name || 'an addon')}">×</button></div>`);
  }
  return `<div class="tab-h"><h3>Add-ons</h3><div class="row" style="flex:1;max-width:620px"><input class="t" id="addAny" placeholder="Paste an addon link: https://…/manifest.json"><button class="btn small" data-add="addAny">+ Add add-on</button></div></div>
    ${out.length ? `<div class="addons">${out.join('')}</div>` : '<p class="lead">No addons on this profile yet, or it has not been opened on a device since signing in.</p>'}`;
}

function progressTab(finished) {
  const p = profile();
  const list = rows(p, 'watch_progress').filter(([, r]) => done(r) === finished).sort((a, b) => (b[1].at || 0) - (a[1].at || 0));
  const title = finished ? 'Watched' : 'Watch progress';
  const count = finished ? `${list.length} watched` : `${list.length} in progress`;
  return `<div class="tab-h"><h3>${title}</h3><span class="quiet">${count}</span></div>
    <div class="lines">${list.map(([k, r]) => {
      const pct = r.len_ms ? Math.min(100, Math.round((r.pos_ms / r.len_ms) * 100)) : 0;
      return `<div class="line"><div class="nm"><b>${esc(r.name)}</b>${r.label ? `<span>${esc(r.label)}</span>` : ''}</div>${finished ? `<span class="quiet">${esc(r.type)}</span>` : `<span class="track"><i style="width:${pct}%"></i></span><span class="quiet mono">${mins(r.pos_ms)} / ${mins(r.len_ms)} (${pct}%)</span>`}<button class="x" title="Remove" data-unrow="watch_progress" data-k="${esc(k)}" data-name="${esc(r.name)}">×</button></div>`;
    }).join('') || '<p class="lead">Nothing here yet.</p>'}</div>`;
}

function libraryTab() {
  const list = rows(profile(), 'watch_library').sort((a, b) => (b[1].added_at || 0) - (a[1].added_at || 0));
  return `<div class="tab-h"><h3>Library</h3><span class="quiet">${list.length} saved</span></div>
    <div class="lines">${list.map(([k, r]) => `<div class="line">${r.poster ? `<span class="thumb" style="background-image:url('${esc(r.poster)}')"></span>` : ''}<div class="nm"><b>${esc(r.name)}</b><span>${esc(r.release_info || '')}</span></div><span class="quiet">${esc(r.type)}</span><button class="x" title="Remove" data-unrow="watch_library" data-k="${esc(k)}" data-name="${esc(r.name)}">×</button></div>`).join('') || '<p class="lead">Nothing saved yet.</p>'}</div>`;
}

async function profilePage() {
  const profiles = Object.entries(data.profiles || {});
  const p = profile();
  if (!p) return pickFirst('Profile');
  const nAddons = Object.keys(p.addons || {}).length;
  const prog = rows(p, 'watch_progress');
  const nLib = rows(p, 'watch_library').length;
  const tabs = { addons: 'Add-ons', settings: 'Settings', progress: 'Watch progress', watched: 'Watched', library: 'Library' };
  const body = profTab === 'addons' ? await addonsTab() : profTab === 'settings' ? settingsTab() : profTab === 'progress' ? progressTab(false) : profTab === 'watched' ? progressTab(true) : libraryTab();
  const a = typeof p.avatar === 'string' && p.avatar.startsWith('http') ? p.avatar : '';
  return `<section class="pane hero3">
      <div><div class="eyebrow">Profile</div><h2>Open one profile and edit it.</h2><p class="lead">Add-ons, settings, progress and Library. Changes save as you make them.</p></div>
      <div class="pickcol"><div class="eyebrow">Choose a profile</div><label class="f">Account</label><select class="t" disabled><option>${esc(session.email)}</option></select><label class="f">Profile</label>${facesRow(profiles, false)}</div>
      <div class="statcol"><div class="ring">${face(p, 'xl')}</div><div class="stats"><div><b>${nAddons}</b><span>Add-ons</span></div><div><b>${prog.length}</b><span>Watching</span></div><div><b>${nLib}</b><span>Library</span></div></div></div>
    </section>
    <section class="pane namebar"><div><label class="f">Profile name</label><input class="t" value="${esc(p.name)}" disabled title="Rename it on a device: Settings, You, Edit profile"></div>
      <div><label class="f">Profile picture link</label><input class="t" id="picLink" placeholder="https://…" value="${esc(a)}"></div>
      ${face(p, 'sm')}<button class="btn ghost small" data-act="pictures">Choose picture</button><button class="btn small" data-act="savepic">Save</button></section>
    ${pickingPicture ? `<section class="pane" style="min-height:0"><div class="tab-h"><h3>Choose a picture</h3><button class="btn ghost small" data-act="nopic">Use the letter</button></div><div class="avatars">${AVATARS.map((n) => `<button class="av ${p.avatar === n ? 'on' : ''}" data-avatar="${n}" style="background-image:url('avatars/${n}.png')"></button>`).join('')}</div></section>` : ''}
    <section class="pane ${wide ? 'full' : ''}"><div class="tabs2">${Object.entries(tabs).map(([k, v]) => `<button class="${k === profTab ? 'on' : ''}" data-proftab="${k}">${v}</button>`).join('')}<button class="exp" data-act="wide" title="Bigger">⤢</button></div>${body}</section>`;
}

// ── Sync desk ──────────────────────────────────────────────────────

const WHAT = {
  addons: ['Add-ons', (p) => Object.keys(p.addons || {}).length],
  settings: ['Settings', (p) => rows(p, 'person_pref').length],
  library: ['Library', (p) => rows(p, 'watch_library').length],
  progress: ['Watch progress', (p) => rows(p, 'watch_progress').filter(([, r]) => !done(r)).length],
  watched: ['Watched history', (p) => rows(p, 'watch_progress').filter(([, r]) => done(r)).length],
};

function deskPlan() {
  const from = data.profiles[desk.from];
  if (!from || !desk.to.size || !desk.what.size) return null;
  const plan = [];
  for (const k of desk.to) {
    const to = data.profiles[k];
    if (!to) continue;
    const lines = [];
    for (const w of desk.what) {
      const n = WHAT[w][1](from);
      const had = WHAT[w][1](to);
      lines.push(`${WHAT[w][0]}: ${desk.mode === 'replace' ? `${had} replaced by ${n}` : `${n} copied in, ${had} already there`}`);
    }
    plan.push({ name: to.name, lines });
  }
  return plan;
}

function applyDesk(copy) {
  const from = copy.profiles[desk.from];
  for (const k of desk.to) {
    if (!copy.profiles[k]) continue;
    const to = ensureProfile(copy, k);
    const tables = (src) => src?.tables || {};
    const copyRows = (t, keep) => {
      const src = Object.entries(tables(from)[t] || {}).filter(([, r]) => keep(r));
      const dst = (to.tables[t] ||= {});
      if (desk.mode === 'replace') for (const [rk, r] of Object.entries(dst)) if (keep(r)) delete dst[rk];
      for (const [rk, r] of src) dst[rk] = JSON.parse(JSON.stringify(r));
    };
    if (desk.what.has('addons')) {
      if (desk.mode === 'replace') to.addons = {};
      for (const [ak, a] of Object.entries(from.addons || {})) to.addons[ak] = { ...a };
    }
    if (desk.what.has('settings')) copyRows('person_pref', () => true);
    if (desk.what.has('library')) copyRows('watch_library', () => true);
    if (desk.what.has('progress')) copyRows('watch_progress', (r) => !done(r));
    if (desk.what.has('watched')) copyRows('watch_progress', (r) => done(r));
  }
}

function deskPage() {
  const profiles = Object.entries(data.profiles || {});
  const from = data.profiles[desk.from];
  const plan = desk.preview ? deskPlan() : null;
  return `<div class="eyebrow">Sync desk</div><h1>Copy one profile's setup to others.</h1><p class="lead">Pick a profile to copy from, choose what to copy and where, and check the preview before anything is saved.</p>
    <div class="desk"><div>
      <section class="pane mini"><div class="num">1</div><div class="grow"><b>Choose source</b><span>${from ? `${esc(from.name)} · ${esc(session.email)}` : 'The profile to copy from'}</span></div></section>
      <div class="faces tight">${profiles.map(([k, p]) => `<button class="face sm ${k === desk.from ? 'on' : ''}" data-from="${esc(k)}">${face(p, 'sm')}${esc(p.name)}</button>`).join('')}</div>
      <section class="pane mini"><div class="num">2</div><div class="grow"><b>Choose recipients</b><span>${desk.to.size ? [...desk.to].map((k) => esc(data.profiles[k]?.name)).join(', ') : 'One or more profiles to receive it'}</span></div></section>
      <div class="faces tight">${profiles.filter(([k]) => k !== desk.from).map(([k, p]) => `<button class="face sm ${desk.to.has(k) ? 'on' : ''}" data-to="${esc(k)}">${face(p, 'sm')}${esc(p.name)}</button>`).join('') || '<p class="lead">Make another profile first.</p>'}</div>
      <section class="pane" style="min-height:0"><div class="tab-h"><h3><span class="num">3</span> What to carry over</h3></div>
        ${Object.entries(WHAT).map(([k, [label, count]]) => `<label class="pick"><input type="checkbox" data-what="${k}" ${desk.what.has(k) ? 'checked' : ''}><b>${label}</b><span class="quiet mono">${from ? count(from) : 0} items</span></label>`).join('')}
      </section></div>
      <section class="pane review"><h3 class="h3" style="margin-top:0">Review summary</h3>
        ${plan ? plan.map((x) => `<div class="key"><div class="head"><b>${esc(x.name)}</b></div>${x.lines.map((l) => `<p style="margin:4px 0">${esc(l)}</p>`).join('')}</div>`).join('') : '<div class="emptybox"><b>Choose recipients to see a change summary</b><span>Select one or more profiles to preview what will be copied before applying any changes.</span></div>'}
        <div class="deskfoot"><b>Mode</b><select class="t" id="deskMode"><option value="merge" ${desk.mode === 'merge' ? 'selected' : ''}>Merge</option><option value="replace" ${desk.mode === 'replace' ? 'selected' : ''}>Replace</option></select>
        <button class="btn ghost small" data-act="preview">Preview changes</button><button class="btn small" data-act="apply" ${desk.from && desk.to.size && desk.what.size ? '' : 'disabled'}>Apply to ${desk.to.size} profile${desk.to.size === 1 ? '' : 's'}</button></div>
        <p class="quiet" style="font-size:13px;margin:8px 0 0">Merge adds to what is already there; where both have the same thing, the copied one wins. Replace clears those parts on the recipients first.</p>
      </section></div>`;
}

// ── Other pages ────────────────────────────────────────────────────

function keysPage() {
  return `<div class="eyebrow">API keys</div><h1>Keys for the whole account.</h1><p class="lead">Every device and profile on this account uses them.</p><section class="pane" style="max-width:860px">${stepTwo()}</section>`;
}

function accountPage() {
  return `<div class="eyebrow">Vesper accounts</div><h1>The account you manage.</h1><p class="lead">Sign in once. This page keeps you signed in, so your profiles are here on any device where you sign in.</p>
    <section class="pane" style="max-width:640px;min-height:0"><div class="kv2"><span>Status</span><b style="color:var(--gold)">Signed in</b></div>
    <div class="kv2"><span>Email</span><b>${esc(session.email)}</b></div><div class="kv2"><span>Profiles</span><b>${Object.keys(data.profiles || {}).length}</b></div>
    <button class="btn wide" data-act="signout">Sign out</button></section>`;
}

// ── The frame ──────────────────────────────────────────────────────

const NAV = [
  ['Workspace', [['account', 'Vesper accounts', 'M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM2 21c.8-4 3.6-6 7-6s6.2 2 7 6M17 11a3 3 0 1 0 0-6M19 15c1.8.6 2.8 2.4 3 5'], ['wizard', 'Setup wizard', 'M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M5.6 18.4l2.1-2.1M16.3 7.7l2.1-2.1'], ['home', 'Home', 'M3 11l9-7 9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z'], ['profile', 'Profile', 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21c1-4 4-6 8-6s7 2 8 6']]],
  ['Tools', [['desk', 'Sync desk', 'M12 3l9 5-9 5-9-5zM3 13l9 5 9-5'], ['keys', 'API keys', 'M8 19a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM11 12l9-9M17 6l3 3M14 9l2 2']]],
];
const CRUMBS = { account: 'Vesper accounts', wizard: 'Setup wizard', home: 'Home', profile: 'Profile', desk: 'Sync desk', keys: 'API keys', account: 'Account' };

function rail() {
  const icon = (d) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="${d}"/></svg>`;
  return `<div class="brandrow"><svg class="logo" viewBox="0 0 32 32"><use href="#mark"/></svg><span class="lbl brandname">Vesper <em>Setup</em></span></div>
    ${NAV.map(([title, items]) => `<div class="navsec"><div class="lbl navtitle">${title}</div>${items.map(([id, label, d]) => `<button class="nav ${page === id ? 'on' : ''}" data-page="${id}" title="${label}">${icon(d)}<span class="lbl">${label}</span>${id === 'account' ? '<span class="lbl count">1</span>' : ''}</button>`).join('')}</div>`).join('')}
    <div class="grow"></div>
    <button class="nav" data-act="rail" title="${narrowRail ? 'Show labels' : 'Hide labels'}">${icon(narrowRail ? 'M9 6l6 6-6 6' : 'M15 6l-6 6 6 6')}<span class="lbl">Collapse</span></button>
    <button class="nav" data-act="theme" title="Dark mode">${icon('M21 13A9 9 0 1 1 11 3a7 7 0 0 0 10 10z')}<span class="lbl">Dark mode</span><span class="lbl sw ${light ? '' : 'on'}" style="margin-left:auto"><i></i></span></button>
    <button class="acct" data-page="account" title="Account"><span class="me">${esc((session.email || '?')[0].toUpperCase())}</span><span class="lbl"><b>${esc(session.email)}</b><small>1 account</small></span><span class="lbl" style="margin-left:auto;color:var(--text3)">⌃</span></button>`;
}

async function render() {
  if (!session || !data) return;
  $('#app').classList.toggle('narrow', narrowRail);
  $('#rail').innerHTML = rail();
  $('#crumb').textContent = CRUMBS[page];
  const html = page === 'wizard' ? await wizard() : page === 'home' ? await homePage() : page === 'profile' ? await profilePage() : page === 'desk' ? deskPage() : page === 'keys' ? keysPage() : accountPage();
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
    if (!picked && Object.keys(data.profiles).length === 1) picked = Object.keys(data.profiles)[0];
    desk.from ||= picked;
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

function setAvatar(v, what) {
  change(what, (copy) => {
    if (copy.profiles[picked]) copy.profiles[picked].avatar = v;
  });
}

function reorder(key, toKey, by) {
  change('Moved an addon', (copy) => {
    const p = ensureProfile(copy, picked);
    const list = Object.keys(p.addons).sort((a, b) => (p.addons[a].pos || 0) - (p.addons[b].pos || 0));
    const from = list.indexOf(key);
    if (from < 0) return;
    list.splice(from, 1);
    const at = toKey ? Math.max(0, list.indexOf(toKey)) : Math.min(list.length, Math.max(0, from + by));
    list.splice(at, 0, key);
    list.forEach((k, i) => (p.addons[k].pos = i + 1));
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
  if (d.step) {
    const n = Number(d.step);
    if (n === 1 || profile()) step = n;
    return render();
  }
  if (d.first) {
    firstChoice = d.first;
    if (d.pageTo) page = d.pageTo;
    return render();
  }
  if (d.pick) {
    picked = d.pick;
    localStorage.setItem(PICKED, picked);
    pickingPicture = false;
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
  if (d.enable) {
    return change('Switched an addon', (copy) => {
      const a = ensureProfile(copy, picked).addons[d.enable];
      if (a) a.enabled = a.enabled === 0 ? 1 : 0;
    });
  }
  if (d.move) return reorder(d.move, null, Number(d.by));
  if (d.key) return saveKey(d.key);
  if (d.unkey) {
    e.preventDefault();
    return change(`Removed the ${d.unkey === 'tmdb' ? 'TMDB' : 'MDBList'} key`, (copy) => {
      delete copy.keys[d.unkey];
    });
  }
  if (d.pref && t.tagName === 'BUTTON') return setPersonPref(d.pref, d.val, `Changed ${t.closest('.set')?.querySelector('b')?.textContent || 'a setting'}`);
  if (d.look) {
    const look = lookOf();
    look[d.look] = d.val === 'true' ? true : d.val === 'false' ? false : d.val;
    return setPersonPref('watch.look', JSON.stringify(look), `Changed ${t.closest('.set')?.querySelector('b')?.textContent || 'the look'}`);
  }
  if (d.settab) {
    setTab = d.settab;
    return render();
  }
  if (d.proftab) {
    profTab = d.proftab;
    return render();
  }
  if (d.unrow) {
    return change(`Removed ${d.name}`, (copy) => {
      delete ensureProfile(copy, picked).tables[d.unrow]?.[d.k];
    });
  }
  if (d.avatar) return setAvatar(d.avatar, 'Changed the picture');
  if (d.from) {
    desk.from = d.from;
    desk.to.delete(d.from);
    desk.preview = null;
    return render();
  }
  if (d.to) {
    desk.to.has(d.to) ? desk.to.delete(d.to) : desk.to.add(d.to);
    desk.preview = null;
    return render();
  }
  switch (d.act) {
    case 'create':
      return createProfile();
    case 'exit':
      step = 1;
      firstChoice = null;
      return render();
    case 'finish':
      page = 'home';
      step = 1;
      toast('All set. Open Vesper on your devices.');
      return render();
    case 'signout':
      return signOut();
    case 'rail':
      narrowRail = !narrowRail;
      localStorage.setItem('vesper.setup.rail', narrowRail ? 'narrow' : 'wide');
      return render();
    case 'theme':
      light = !light;
      localStorage.setItem('vesper.setup.theme', light ? 'light' : 'dark');
      document.documentElement.classList.toggle('light', light);
      return render();
    case 'wide':
      wide = !wide;
      return render();
    case 'pictures':
      pickingPicture = !pickingPicture;
      return render();
    case 'nopic':
      return setAvatar(null, 'Back to the letter');
    case 'savepic': {
      const v = ($('#picLink')?.value || '').trim();
      if (v && !/^https?:\/\//.test(v)) return toast('Paste a link that starts with https://', true);
      return setAvatar(v || null, v ? 'Picture from a link' : 'Back to the letter');
    }
    case 'preview':
      desk.preview = true;
      if (!deskPlan()) toast('Choose a source, recipients and what to carry over.', true);
      return render();
    case 'apply': {
      const names = [...desk.to].map((k) => data.profiles[k]?.name).join(', ');
      if (!confirm(`Copy from ${data.profiles[desk.from]?.name} to ${names} (${desk.mode})?`)) return;
      await change(`Copied ${data.profiles[desk.from]?.name} to ${names}`, applyDesk);
      desk.preview = true;
      return render();
    }
  }
});

document.addEventListener('change', (e) => {
  const el = e.target;
  if (el.matches('select[data-pref]')) setPersonPref(el.dataset.pref, el.value, `Play does: ${el.selectedOptions[0].textContent}`);
  if (el.id === 'deskMode') {
    desk.mode = el.value;
    render();
  }
  if (el.dataset.what) {
    el.checked ? desk.what.add(el.dataset.what) : desk.what.delete(el.dataset.what);
    render();
  }
});

// Addons are put in order by dragging, too.
let dragging = null;
document.addEventListener('dragstart', (e) => {
  dragging = e.target.closest?.('[data-drag]')?.dataset.drag || null;
});
document.addEventListener('dragover', (e) => {
  if (dragging && e.target.closest?.('[data-drag]')) e.preventDefault();
});
document.addEventListener('drop', (e) => {
  const over = e.target.closest?.('[data-drag]')?.dataset.drag;
  if (dragging && over && over !== dragging) {
    e.preventDefault();
    reorder(dragging, over, 0);
  }
  dragging = null;
});

document.addEventListener('keydown', (e) => {
  if (e.key !== 'Enter' || !e.target.matches?.('input.t')) return;
  const id = e.target.id;
  if (id === 'newName') createProfile();
  else if (id.startsWith('key-')) saveKey(id.slice(4));
  else if (id === 'addStream' || id === 'addMeta' || id === 'addAny') addAddon(e.target.value, e.target);
  else if (id === 'picLink') document.querySelector('[data-act="savepic"]')?.click();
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
