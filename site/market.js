// Vesper Setup, Marketplace: add-ons, collections and badges, each a click
// away from the profile you pick here. Runs after app.js and uses its state.

// ── What the Marketplace offers ────────────────────────────────────
// Add to these lists freely. An add-on with "manifest" is added in one click;
// one with only "site" is set up there first, then its link pasted back.

const MARKET_ADDONS = {
  streams: {
    lead: 'The ones most people start with.',
    staples: [
      { name: 'AIOStreams', about: 'One hub for every other source', site: 'https://aiostreams.elfhosted.com/stremio/configure', setup: 'Choose server' },
      { name: 'Torrentio', about: 'Torrents, debrid optional', site: 'https://torrentio.strem.fun/configure', manifest: 'https://torrentio.strem.fun/manifest.json' },
      { name: 'Comet', about: 'Fast, made for debrid', site: 'https://comet.elfhosted.com/configure' },
    ],
    groups: [
      { title: 'Aggregators', note: 'many sources, one sorted list', tone: 'good', items: [
        { name: 'AIOStreams', about: 'Wraps the others, filters and sorts', site: 'https://aiostreams.elfhosted.com/stremio/configure' },
      ] },
      { title: 'Torrent sources', note: 'debrid optional', tone: 'good', items: [
        { name: 'Torrentio', about: 'The classic', site: 'https://torrentio.strem.fun/configure', manifest: 'https://torrentio.strem.fun/manifest.json' },
        { name: 'MediaFusion', about: 'Strong on regional and non-English', site: 'https://mediafusion.elfhosted.com/configure' },
        { name: 'Comet', about: 'Light and quick', site: 'https://comet.elfhosted.com/configure' },
      ] },
      { title: 'Subtitles', note: 'in your language', items: [
        {"name": "OpenSubtitles v3", "about": "Stremio's own, no account needed", "site": "https://www.opensubtitles.com", "manifest": "https://opensubtitles-v3.strem.io/manifest.json"},
        {"name": "OpenSubtitles v3 PRO", "about": "More choices, with a free OpenSubtitles account", "site": "https://stremio-addons.net/addons/opensubtitles-pro"},
        {"name": "SubSource", "about": "Fresh, well-synced files for new releases", "site": "https://stremio-addons.net/addons/subsource-subtitles"},
        {"name": "SubMaker", "about": "Many sources, with AI translation if you want it", "site": "https://submaker.elfhosted.com"},
        {"name": "Community Subtitles", "about": "Subtitles people matched to each release", "site": "https://stremio-community-subtitles.top"},
      ] },
    ],
  },
  catalogues: {
    lead: 'Rows for Home, posters and descriptions.',
    staples: [
      { name: 'Vesper Catalog', about: "Vesper's own lists, from TMDB", manifest: 'vesper://catalog', mark: true },
      { name: 'AIOMetadata', about: 'Rich metadata, custom catalogs', site: 'https://aiometadata.elfhosted.com/configure' },
      { name: 'Cinemeta', about: "Stremio's own, popular and featured", manifest: 'https://v3-cinemeta.strem.io/manifest.json' },
    ],
    groups: [
      { title: 'Metadata', note: 'posters, details and Home rows', tone: 'good', items: [
        { name: 'AIOMetadata', about: 'TMDB, TVDB, MAL, MDBList and Trakt lists', site: 'https://aiometadata.elfhosted.com/configure' },
        { name: 'Cinemeta', about: 'Simple and always there', manifest: 'https://v3-cinemeta.strem.io/manifest.json' },
      ] },
      { title: 'Smart lists', note: 'picked for you', tone: 'new', items: [
        { name: 'Bingecat', about: 'AI picks and mood rows', site: 'https://bingecat.com' },
      ] },
      { title: 'Anime', note: '', items: [
        { name: 'Anime Kitsu', about: 'Anime catalogs and details', manifest: 'https://anime-kitsu.strem.fun/manifest.json' },
      ] },
    ],
  },
};

// More collections to install, beside the three every profile starts with.
const MARKET_COLLECTIONS = [
  ...DEFAULT_COLLECTIONS.map((c) => ({ ...c, about: { discover: 'Trending, popular and top rated, as poster stacks.', streaming: 'One card per service, in its own color.', genres: 'Fifteen genres, films and shows together.' }[c.id] })),
  { id: 'animated', title: 'Anime & Animation', about: 'Anime, Crunchyroll and animated films for all ages.', folders: [
    fold('anime-series', 'Anime Series', [src('series', 'vc.anime')], { art: 'posters' }),
    fold('anime-movies', 'Anime Movies', [src('movie', 'vc.anime')], { art: 'posters' }),
    fold('crunchyroll-shows', 'Crunchyroll', [src('series', 'vc.crunchyroll')], { color: '#f47521' }),
    genreFold('animated', 'Animated', 'Animation', 'Animation'),
    fold('family-time', 'Family Time', [src('movie', 'vc.family'), src('series', 'vc.family')]),
  ] },
  { id: 'critics', title: "Critics' Picks", about: 'Acclaimed, top rated, world cinema and documentaries.', folders: [
    fold('acclaimed', 'Critically Acclaimed', [src('movie', 'vc.acclaimed'), src('series', 'vc.acclaimed')]),
    fold('best-movies', 'Best Movies', [src('movie', 'vc.top')], { art: 'posters' }),
    fold('best-shows', 'Best Shows', [src('series', 'vc.top')], { art: 'posters' }),
    fold('world', 'World Cinema', [src('movie', 'vc.world')]),
    fold('docs', 'Documentaries', [src('movie', 'vc.docs'), src('series', 'vc.docs')]),
  ] },
  { id: 'now', title: 'New & Upcoming', about: 'In cinemas, coming soon and new episodes this week.', folders: [
    fold('in-cinemas', 'In Cinemas', [src('movie', 'vc.cinemas')], { art: 'posters' }),
    fold('coming-soon', 'Coming Soon', [src('movie', 'vc.soon')], { art: 'posters' }),
    fold('airing-today', 'Airing Today', [src('series', 'vc.today')]),
    fold('this-week', 'New This Week', [src('series', 'vc.week')]),
  ] },
];

// Badge sets made for Nuvio by their authors, read straight from their own
// repositories (the same files Badger lists). Vesper reads them as they are.
const MARKET_BADGES = [
  { id: 'nard', title: 'NardBadges', by: 'vowl313', home: 'https://github.com/vowl313/NardBadges',
    about: 'The big one: 100+ badges for resolution, source, HDR, audio, channels, encoder, streaming service and language.',
    versions: [['Standard', 'https://raw.githubusercontent.com/vowl313/NardBadges/refs/heads/main/NardBadges.json']] },
  { id: 'elite', title: 'Elite Badges', by: 'leonevz', home: 'https://github.com/leonevz/Elite-Badges',
    about: 'A polished, premium-looking set of 31: source, resolution, HDR, codec, audio and channels.',
    versions: [['Standard', 'https://raw.githubusercontent.com/leonevz/Elite-Badges/main/badges.json']] },
  { id: 'minimalist', title: 'Minimalist', by: 'sweatycab', home: 'https://github.com/sweatycab/nuvio-minimalist-badges',
    about: 'Clean, quiet icon badges made for the TV app, easy to read from the sofa.',
    versions: [['White', 'https://raw.githubusercontent.com/sweatycab/nuvio-minimalist-badges/main/badges-white.json'], ['Mixed', 'https://raw.githubusercontent.com/sweatycab/nuvio-minimalist-badges/main/badges-mixed.json']] },
  { id: 'betterformatter', title: 'BetterFormatter', by: '9mousaa', home: 'https://github.com/9mousaa/BetterFormatter',
    about: 'Colour or mono badges. Its "Best" badges only appear when AIOStreams uses BetterFormatter\'s own formatter.',
    versions: [['Colored', 'https://raw.githubusercontent.com/9mousaa/BetterFormatter/main/presets/colored-bgb-combo-nodv.json'], ['Mono', 'https://raw.githubusercontent.com/9mousaa/BetterFormatter/main/presets/mono-bgb-combo-nodv.json']] },
];

// Each set's file, fetched once: for its count, its preview and to install it.
const mkSets = new Map();
function mkSet(url) {
  if (!mkSets.has(url)) {
    const got = fetch(url).then((r) => (r.ok ? r.text() : Promise.reject(new Error(r.status)))).then((text) => {
      const j = JSON.parse(text);
      const list = (j.filters || j.badges || (Array.isArray(j) ? j : [])).filter((x) => x && x.isEnabled !== false);
      return { text, list };
    });
    mkSets.set(url, got.catch(() => null));
  }
  return mkSets.get(url);
}
const mkVersion = {};

// The list itself lives in marketplace.json, beside this page, so it can be
// changed without touching code; the one above is used if that file is missing.
let mkData = null;
function mkLoad() {
  mkData ||= fetch('marketplace.json', { cache: 'no-store' })
    .then((r) => (r.ok ? r.json() : null))
    .then((j) => (j?.streams && j?.catalogues ? j : MARKET_ADDONS))
    .catch(() => MARKET_ADDONS);
  return mkData;
}

// ── State ──────────────────────────────────────────────────────────

let mkTab = 'streams';
let mkFind = '';
let mkPasteFor = null;
const mkOpen = new Set(['0', '1', '2', '3', '4', '5', '6', '7', '8', '9']);
const mkUp = new Map(); // site → 'up' | 'down' | Promise

const mkHost = (x) => {
  try {
    return new URL(x).host;
  } catch {
    return 'built in';
  }
};

// A site answers if a plain request reaches it at all (a VPN or a block makes it fail).
function mkProbe(x) {
  const url = x.manifest && !x.manifest.startsWith('vesper:') ? x.manifest : x.site;
  if (!url) return 'up';
  if (!mkUp.has(url)) {
    const ask = Promise.race([fetch(url, { mode: 'no-cors', cache: 'no-store' }).then(() => 'up'), new Promise((r) => setTimeout(() => r('down'), 9000))]).catch(() => 'down');
    mkUp.set(url, ask);
    ask.then((v) => {
      mkUp.set(url, v);
      document.querySelectorAll(`[data-up="${CSS.escape(url)}"]`).forEach((el) => {
        el.className = `up ${v}`;
        el.textContent = v === 'up' ? 'Up' : 'No answer';
      });
    });
  }
  const v = mkUp.get(url);
  return typeof v === 'string' ? v : 'wait';
}

const mkStatus = (x) => {
  const url = x.manifest && !x.manifest.startsWith('vesper:') ? x.manifest : x.site;
  const v = mkProbe(x);
  return `<span class="up ${v}" data-up="${esc(url || '')}">${v === 'up' ? 'Up' : v === 'down' ? 'No answer' : 'Checking'}</span>`;
};

// The add-on's own logo if the list names one, else its site's icon, else its first letter.
const mkLetter = (x) => {
  if (x.mark) return '<svg class="mklogo" viewBox="0 0 32 32"><use href="#mark"/></svg>';
  const host = mkHost(x.site || x.manifest || '');
  const img = x.logo || (host && host !== 'built in' ? `https://icons.duckduckgo.com/ip3/${host}.ico` : null);
  const letter = esc(x.name[0]);
  return img ? `<span class="mklogo"><img src="${esc(img)}" alt="" onerror="this.replaceWith(document.createTextNode('${letter}'))"></span>` : `<span class="mklogo">${letter}</span>`;
};

async function mkHave() {
  const have = new Set();
  for (const a of Object.values(profile()?.addons || {})) have.add(a.link);
  return have;
}

// ── The page ───────────────────────────────────────────────────────

function mkWho() {
  const list = Object.entries(data.profiles || {});
  if (!list.length) return '<div class="mkwho"><span class="quiet">No profiles yet. Make one in the Setup wizard first.</span></div>';
  return `<div class="mkwho"><span class="quiet">Adding to</span>${list.map(([k, p]) => `<button class="mkp ${k === picked ? 'on' : ''}" data-pick="${esc(k)}">${face(p, 'sm')}${esc(p.name)}</button>`).join('')}</div>`;
}

async function marketPage() {
  const tabs = [['streams', 'Streams'], ['catalogues', 'Catalogues'], ['plugins', 'Plugins'], ['collections', 'Collections'], ['badges', 'Badges']];
  const body = mkTab === 'plugins' ? mkPlugins() : mkTab === 'collections' ? await mkCollections() : mkTab === 'badges' ? await mkBadges() : await mkAddons((await mkLoad())[mkTab]);
  return `<div class="mk">
    <header class="mkhero"><div><div class="eyebrow">Marketplace</div><h1>Streams, catalogues, plugins, collections, badges.</h1>
    <p class="lead">Set add-ons up on their own sites, then paste the link they give you to add them to your profiles. Collections and badges install straight from here.</p>
    <div class="mktabs">${tabs.map(([id, n]) => `<button class="${mkTab === id ? 'on' : ''}" data-mktab="${id}">${n}</button>`).join('')}</div></div>
    <svg class="mkmark" viewBox="0 0 32 32"><use href="#mark"/></svg></header>
    ${mkWho()}${body}</div>${mkInstall ? await mkInstallHtml() : ''}`;
}

function mkCard(x, have, small) {
  const base = x.manifest ? addonBase(x.manifest) : null;
  const added = base && have.has(base);
  const add = added
    ? '<button class="btn ghost small" disabled>Added</button>'
    : `<button class="btn ghost small" ${x.manifest ? `data-add-link="${esc(x.manifest)}"` : `data-mkpaste="${esc(x.name)}"`}>Add</button>`;
  if (small) {
    return `<div class="mkitem">${mkLetter(x)}<div class="nm"><b>${esc(x.name)}</b><span>${mkStatus(x)} ${esc(x.site ? mkHost(x.site) : mkHost(x.manifest))}${x.about ? ` · ${esc(x.about)}` : ''}</span></div>
      ${x.site ? `<a class="btn ghost small" href="${esc(x.site)}" target="_blank" rel="noopener">Open</a>` : ''}${add}</div>`;
  }
  return `<div class="mkstaple"><div class="top">${mkLetter(x)}<div class="nm"><b>${esc(x.name)}</b><span>${esc(x.about)}</span></div>${mkStatus(x)}</div>
    <div class="row">${x.site ? `<a class="btn small grow1" href="${esc(x.site)}" target="_blank" rel="noopener">${esc(x.setup || 'Open site')}</a>` : `<span class="quiet grow1">Nothing to set up.</span>`}${add}</div></div>`;
}

// Posters for the Catalogues banner: this week's trending, if the account has a TMDB key.
let mkPosters = null;
function mkPosterList() {
  const key = data?.keys?.tmdb;
  if (!key) return [];
  mkPosters ||= fetch(`https://api.themoviedb.org/3/trending/all/week?api_key=${encodeURIComponent(key)}`)
    .then((r) => (r.ok ? r.json() : null))
    .then((j) => (j?.results || []).filter((x) => x.poster_path).slice(0, 8).map((x) => `https://image.tmdb.org/t/p/w342${x.poster_path}`))
    .catch(() => []);
  return mkPosters;
}

async function mkHomeBanner() {
  const posters = await mkPosterList();
  const tiles = posters.length ? posters.map((u) => `<img src="${esc(u)}" alt="" loading="lazy">`).join('') : Array.from({ length: 8 }, (_, i) => `<i style="--h:${(i * 37) % 360}"></i>`).join('');
  return `<section class="pane mkpane mkbanner"><div class="txt"><h2>Configure on Vesper</h2>
    <h3>Your home screen, <em>row by row.</em></h3>
    <p>Pick the rows on your home screen: trending, streaming services, anime and lists from anywhere. See how it will look, put them in order, and Vesper sets it up on every device.</p>
    <div class="row"><button class="btn" data-page="wizard" data-mkstep="4">Configure on Vesper</button><button class="btn ghost" data-page="home">See my home screen</button></div></div>
    <div class="posters">${tiles}</div></section>`;
}

async function mkAddons(set) {
  const have = await mkHave();
  const q = mkFind.trim().toLowerCase();
  const hit = (x) => !q || `${x.name} ${x.about} ${x.site || ''} ${x.manifest || ''}`.toLowerCase().includes(q);
  const count = set.groups.reduce((n, g) => n + g.items.length, 0);
  const groups = set.groups.map((g, i) => {
    const items = g.items.filter(hit);
    if (q && !items.length) return '';
    const open = q || mkOpen.has(String(i));
    return `<div class="mkgroup"><button class="mkgh" data-mkfold="${i}"><b class="${g.tone || ''}">${esc(g.title)}</b><span>${esc(g.note)}</span><em>${items.length} ${open ? '⌃' : '⌄'}</em></button>
      ${open ? `<div class="mkgrid">${items.map((x) => mkCard(x, have, true)).join('')}</div>` : ''}</div>`;
  }).join('');
  return `${mkTab === 'catalogues' ? await mkHomeBanner() : ''}<section class="pane mkpane"><div class="mkh"><h2>Staples</h2><span class="quiet">${esc(set.lead)}</span></div>
      <div class="mkstaples">${set.staples.map((x) => mkCard(x, have)).join('')}</div></section>
    <section class="pane mkpane"><div class="mkh"><h2>Everything else</h2><span class="pillcount">${count} add-ons</span></div>
      <div class="mkpaste ${mkPasteFor ? 'on' : ''}"><div><b>${mkPasteFor ? `Paste the link ${esc(mkPasteFor)} gave you` : 'Have a link already?'}</b><span>Any add-on works: paste the link that ends in manifest.json.</span></div>
        <input class="t" id="mkLink" placeholder="https://…/manifest.json"><button class="btn small" data-add="mkLink">Add</button></div>
      <input class="t mkfind" id="mkFind" placeholder="Search add-ons by name or site…" value="${esc(mkFind)}">
      ${groups || '<p class="lead">Nothing matches that.</p>'}</section>`;
}

function mkPlugins() {
  return `<section class="pane mkpane mkempty"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M9 3h6v3a2 2 0 1 0 4 0V3h2v6h-3a2 2 0 1 0 0 4h3v8h-6v-3a2 2 0 1 0-4 0v3H3v-8h3a2 2 0 1 0 0-4H3V3z"/></svg>
    <h2>Plugins are on the way.</h2><p class="lead">Vesper does not run plugins yet. When it does, they will install from here, onto the profile you pick, like everything else.</p>
    <button class="btn ghost small" data-mktab="collections">Look at collections</button></section>`;
}

const MK_TAGS = { discover: ['trending', 'popular', 'top rated'], streaming: ['streaming', 'services', 'netflix'], genres: ['genres', 'movies', 'shows'], animated: ['anime', 'family', 'crunchyroll'], critics: ['awards', 'world', 'documentary'], now: ['new', 'cinemas', 'episodes'] };

// A shared collection's file, read once and turned into Vesper's form.
const mkColFiles = new Map();
function mkColFile(file) {
  if (!mkColFiles.has(file)) {
    mkColFiles.set(file, fetch(file, { cache: 'no-store' }).then((r) => (r.ok ? r.json() : null)).then((j) => (j ? mkNormalize(j) : null)).catch(() => null));
  }
  return mkColFiles.get(file);
}

const mkAddonName = (id) => ({ [VC]: 'Vesper Catalog', 'aio-metadata': 'AIOMetadata', 'com.linvo.cinemeta': 'Cinemeta' })[id] || id;

function mkColCard(c, { list, about, tags, by, home, image, install, there, p }) {
  const folders = list.flatMap((x) => x.folders);
  const sources = folders.reduce((n, f) => n + f.sources.length, 0);
  const addons = [...new Set(folders.flatMap((f) => f.sources.map((x) => x.addon)))];
  const shot = image
    ? `<img src="${esc(image)}" alt="" loading="lazy">`
    : `<div class="lbl">${esc(c.title)}</div><div class="tiles">${folders.slice(0, 8).map((f, i) => `<span class="${i === 0 ? 'lit' : ''}" style="${f.color ? `background:${esc(f.color)}` : `--h:${(i * 47 + c.title.length * 13) % 360}`}">${esc(f.title)}</span>`).join('')}</div>`;
  return `<article class="mkcard"><div class="shot ${image ? 'pic' : ''}">${shot}</div>
    <div class="body"><b>${esc(c.title)}</b>${by ? `<small class="by">by ${home ? `<a href="${esc(home)}" target="_blank" rel="noopener">${esc(by)}</a>` : esc(by)}</small>` : ''}<p>${esc(about || '')}</p>
    <div class="tags">${(tags || []).slice(0, 4).map((t) => `<span>${esc(t)}</span>`).join('')}</div>
    <div class="stats"><div><b>${folders.length}</b><small>Folders</small></div><div><b>${sources}</b><small>Sources</small></div><div><b>${addons.length}</b><small>Add-on${addons.length === 1 ? '' : 's'}</small></div></div>
    <div class="needs">Needs: ${addons.map(mkAddonName).map(esc).join(', ') || 'nothing'}</div>
    <div class="row">${there ? `<span class="have">On ${esc(p?.name || 'profile')}</span><button class="btn ghost small" ${install}>Reset</button>` : `<span class="quiet">Ready to install</span><button class="btn small" ${install}>Install to profile</button>`}</div></div></article>`;
}

async function mkCollections() {
  const p = profile();
  const mine = new Set(collectionsOf(p).map((c) => c.id));
  const q = mkFind.trim().toLowerCase();
  const hit = (text) => !q || text.toLowerCase().includes(q);
  const ours = MARKET_COLLECTIONS.filter((c) => hit(`${c.title} ${c.about} ${(MK_TAGS[c.id] || []).join(' ')} ${c.folders.map((f) => f.title).join(' ')}`));
  // Shared ones: listed in marketplace.json, each file kept in site/collections/.
  const shared = [];
  for (const [n, e] of ((await mkLoad()).collections || []).entries()) {
    const list = e.file ? await mkColFile(e.file) : null;
    if (!list?.length) continue;
    if (!hit(`${e.title} ${e.by || ''} ${e.about || ''} ${(e.tags || []).join(' ')} ${list.flatMap((c) => c.folders.map((f) => f.title)).join(' ')}`)) continue;
    shared.push(mkColCard({ title: e.title }, { list, about: e.about, tags: e.tags, by: e.by, home: e.home, image: e.image, install: `data-mkshared="${n}"`, there: list.every((c) => mine.has(c.id)), p }));
  }
  return `<section class="pane mkpane"><div class="mkh"><h2>Collections</h2><span class="pillcount">${MARKET_COLLECTIONS.length + shared.length} collections</span></div>
    <div class="mkimport"><div><b>Collections from other sites</b><span>Kaptain's, The Kollection, Xperience, BingeCat and the rest share theirs as a Nuvio collections file. Bring it here, and it installs like these.</span></div>
      <input class="t" id="mkColLink" placeholder="https://…/collections.json, or paste the JSON">
      <button class="btn small" data-mkcolimport="1">Import</button>
      <label class="btn ghost small">Choose file<input type="file" id="mkColFile" accept=".json,application/json" hidden></label></div>
    <input class="t mkfind" id="mkFind" placeholder="Search collections by name, tag or folder…" value="${esc(mkFind)}">
    ${shared.length ? `<h3 class="mksub">Community collections</h3><div class="mkbig">${shared.join('')}</div><h3 class="mksub">Vesper's own</h3>` : ''}
    <div class="mkbig">${ours.map((c) => mkColCard(c, { list: [c], about: c.about, tags: MK_TAGS[c.id], install: `data-mkcol="${esc(c.id)}"`, there: mine.has(c.id), p })).join('') || '<p class="lead">Nothing matches that.</p>'}</div></section>`;
}

async function mkBadges() {
  const now = data.prefs?.['addons.badges'] || '';
  const known = [];
  const cards = await Promise.all(MARKET_BADGES.map(async (b) => {
    const at = mkVersion[b.id] || 0;
    const [vname, url] = b.versions[at];
    const set = await mkSet(url);
    for (const [, u] of b.versions) known.push((await mkSet(u))?.text);
    const on = set && now === set.text;
    const shots = (set?.list || []).filter((x) => x.imageURL).slice(0, 7);
    const strip = shots.length
      ? shots.map((x) => `<img src="${esc(x.imageURL)}" alt="${esc(x.name || '')}" title="${esc(x.name || '')}" loading="lazy">`).join('')
      : `<span class="quiet">${set ? 'Text badges' : 'Loading…'}</span>`;
    return `<div class="mkcol badgeset"><div class="strip">${strip}</div>
      <b>${esc(b.title)}</b><small class="by">by <a href="${esc(b.home)}" target="_blank" rel="noopener">${esc(b.by)}</a></small><p>${esc(b.about)}</p>
      ${b.versions.length > 1 ? `<div class="vers">${b.versions.map(([n], i) => `<button class="${i === at ? 'on' : ''}" data-mkver="${b.id}:${i}">${esc(n)}</button>`).join('')}</div>` : ''}
      <div class="row"><span class="quiet">${set ? `${set.list.length} badges` : 'Could not load'}${b.versions.length > 1 ? ` · ${b.versions.length} versions` : ''}</span>
      ${on ? '<span class="have">In use</span>' : `<button class="btn small" data-mkbadge="${esc(url)}" data-name="${esc(`${b.title}${b.versions.length > 1 ? ` (${vname})` : ''}`)}" ${set ? '' : 'disabled'}>Add</button>`}</div></div>`;
  }));
  const own = now !== '' && !known.includes(now);
  return `<section class="pane mkpane"><div class="mkh"><h2>Stream badges</h2><span class="quiet">The little 4K, HDR and Atmos pictures on every stream. For every profile on the account.</span></div>
    <div class="mkcols">${cards.join('')}
      <div class="mkcol another"><div class="strip"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M10 13a5 5 0 0 0 7 0l3-3a5 5 0 0 0-7-7l-1 1M14 11a5 5 0 0 0-7 0l-3 3a5 5 0 0 0 7 7l1-1"/></svg></div>
        <b>Another set</b><small class="by">from a link</small><p>Made your own on Badger, or found one somewhere else? Paste its link, or the JSON itself.${own ? ' <span class="have">Yours is in use.</span>' : ''}</p>
        <input class="t" id="mkBadgeLink" placeholder="https://…/badges.json  or  { … }">
        <div class="row"><a class="btn ghost small" href="https://github.com/Nintle/Badger" target="_blank" rel="noopener">Open Badger</a><button class="btn small" data-mkbadgelink="1">Paste a link</button></div></div>
    </div>
    <div class="mkfoot">${now ? '<button class="btn ghost small" data-mkbadgeoff="1">Back to Vesper\'s own badges</button>' : '<span class="quiet">Vesper\'s own badges are in use.</span>'}</div></section>`;
}

// ── Installing collections ────────────────────────────────────────

let mkInstall = null; // { title, about, list, mode, profile }

// Collections in Vesper's form from Vesper's own JSON or Nuvio's export:
// a list, {list}, {collections}, or a single collection.
// One source in Vesper's form, as the app reads it (watch_collections.dart):
// Nuvio's own TMDB lists and AIOMetadata's plain TMDB lists become Vesper
// Catalog's, so they need nothing more set up.
function mkSource(x) {
  if (!x || typeof x !== 'object') return null;
  const vc = (type, catalog, query) => ({ addon: VC, type, catalog, ...(query ? { query } : {}) });
  if (x.provider === 'tmdb') {
    const media = String(x.mediaType || x.type || '').toLowerCase();
    const tv = media === 'tv' || media === 'series';
    const f = x.filters || {};
    const names = { withGenres: 'with_genres', withoutGenres: 'without_genres', releaseDateGte: tv ? 'first_air_date.gte' : 'primary_release_date.gte', releaseDateLte: tv ? 'first_air_date.lte' : 'primary_release_date.lte', year: tv ? 'first_air_date_year' : 'primary_release_year', voteAverageGte: 'vote_average.gte', voteAverageLte: 'vote_average.lte', voteCountGte: 'vote_count.gte', withOriginalLanguage: 'with_original_language', withOriginCountry: 'with_origin_country', withKeywords: 'with_keywords', withoutKeywords: 'without_keywords', withCompanies: 'with_companies', withoutCompanies: 'without_companies', withNetworks: 'with_networks', withWatchProviders: 'with_watch_providers', withRuntimeGte: 'with_runtime.gte', withRuntimeLte: 'with_runtime.lte' };
    const q = new URLSearchParams();
    for (const [k, n] of Object.entries(names)) if (f[k] != null && `${f[k]}` !== '') q.set(n, `${f[k]}`);
    if (q.has('with_watch_providers')) q.set('watch_region', '{region}');
    if (x.sortBy) q.set('sort_by', tv ? x.sortBy.replace('primary_release_date', 'first_air_date') : x.sortBy);
    return vc(tv ? 'series' : 'movie', 'vc.discover', q.toString().replace(/%7B/g, '{').replace(/%7D/g, '}').replace(/%7C/g, '|'));
  }
  const addon = x.addon || x.addonId;
  const catalog = x.catalog || x.catalogId;
  const genre = x.genre || null;
  if (addon === 'aio-metadata' && !genre && typeof catalog === 'string') {
    const plain = { 'tmdb.top': 'vc.popular', 'tmdb.trending': 'vc.trending', 'tmdb.top_rated': 'vc.top' }[catalog];
    if (plain) return vc(x.type, plain);
    const m = /^tmdb\.discover\.(?:movie|series)\.streaming_[a-z_]*?((?:_\d+)+)\./.exec(catalog);
    if (m) {
      const ids = m[1].split('_').filter(Boolean).slice(0, -1);
      if (ids.length) return vc(x.type, 'vc.discover', `with_watch_providers=${ids.join('|')}&watch_region={region}`);
    }
  }
  return { addon, type: x.type, catalog, ...(genre ? { genre } : {}), ...(x.query ? { query: x.query } : {}) };
}

function mkNormalize(j) {
  const raw = Array.isArray(j) ? j : Array.isArray(j?.list) ? j.list : Array.isArray(j?.collections) ? j.collections : Array.isArray(j?.folders) ? [j] : null;
  if (!raw) return [];
  const str = (o, ...ks) => ks.map((k) => o?.[k]).find((v) => typeof v === 'string' && v.trim())?.trim();
  return raw.filter((c) => c && typeof c.id === 'string').map((c) => ({
    id: c.id,
    title: str(c, 'title', 'name') || 'Collection',
    ...(c.hidden ? { hidden: true } : {}),
    ...(str(c, 'backdrop', 'backdropImageUrl', 'backdropUrl', 'backgroundImageUrl') ? { backdrop: str(c, 'backdrop', 'backdropImageUrl', 'backdropUrl', 'backgroundImageUrl') } : {}),
    folders: (Array.isArray(c.folders) ? c.folders : []).filter((f) => f && typeof f.id === 'string').map((f) => {
      const shape = (str(f, 'shape', 'tileShape') || '').toLowerCase();
      const out = { id: f.id, title: str(f, 'title', 'name') || '', shape: /poster|portrait|tall/.test(shape) ? 'poster' : shape === 'square' ? 'square' : 'landscape', art: f.art === 'posters' ? 'posters' : 'backdrop' };
      for (const [k, ks] of Object.entries({ color: ['color', 'backgroundColor', 'tileColor'], cover: ['cover', 'coverImageUrl', 'coverImage', 'image', 'imageUrl'], logo: ['logo', 'titleLogoUrl', 'logoUrl'], background: ['background', 'backgroundImageUrl', 'backgroundUrl'], gif: ['gif', 'focusGifUrl', 'gifUrl'], emoji: ['emoji', 'coverEmoji'] })) {
        const v = str(f, ...ks);
        if (v) out[k] = v;
      }
      if (f.hideName || f.hideTitle) out.hideName = true;
      if (f.focusGifEnabled === false) delete out.gif;
      if (!out.background && str(f, 'heroBackdropUrl')) out.background = str(f, 'heroBackdropUrl');
      out.sources = (Array.isArray(f.sources) ? f.sources : []).map(mkSource).filter((x) => x && typeof x.addon === 'string' && typeof x.catalog === 'string' && typeof x.type === 'string');
      return out;
    }),
  }));
}

function mkOpenInstall(title, list, about) {
  if (!list.length) return toast('No collections in that.', true);
  mkInstall = { title, about, list, mode: 'merge', profile: picked || Object.keys(data.profiles || {})[0] };
  return render();
}

async function mkImport(t) {
  t = t.trim();
  if (!t) return toast('Paste a link to a collections file, or the JSON, or choose the file.', true);
  let text = t;
  if (/^https?:\/\//i.test(t)) {
    try {
      const r = await fetch(t);
      if (!r.ok) return toast(`That link answered ${r.status}.`, true);
      text = await r.text();
    } catch {
      return toast('That site does not let a web page read it. Download the file and use Choose file.', true);
    }
  }
  return mkImportText(text);
}

function mkImportText(text) {
  let j;
  try {
    j = JSON.parse(text);
  } catch {
    return toast('That is not a collections file.', true);
  }
  const list = mkNormalize(j);
  const title = list.length === 1 ? list[0].title : `${list.length} collections`;
  return mkOpenInstall(title, list, 'From a file you brought.');
}

// Add-on ids the collections use that the chosen profile does not have.
async function mkNeeds(list, key) {
  const want = new Set(list.flatMap((c) => c.folders.flatMap((f) => f.sources.map((x) => x.addon))));
  const have = new Set();
  for (const a of Object.values(data.profiles?.[key]?.addons || {})) {
    const m = await manifestOf(a.link);
    if (a.link === VESPER_CATALOG) have.add(VC);
    if (m?.id) have.add(m.id);
  }
  return [...want].filter((x) => !have.has(x));
}

async function mkInstallHtml() {
  const i = mkInstall;
  const folders = i.list.reduce((n, c) => n + c.folders.length, 0);
  const sources = i.list.reduce((n, c) => n + c.folders.reduce((m, f) => m + f.sources.length, 0), 0);
  const needs = await mkNeeds(i.list, i.profile);
  const names = { [VC]: 'Vesper Catalog', 'aio-metadata': 'AIOMetadata', 'com.linvo.cinemeta': 'Cinemeta' };
  const profiles = Object.entries(data.profiles || {});
  return `<div class="modal"><div class="mbox mkinstall"><div class="mtop"><div><h3>Install ${esc(i.title)}</h3><p class="quiet">Adds ${i.list.length === 1 ? 'this collection' : 'these collections'} to one profile.</p></div><button class="x" data-mkiclose="1">×</button></div>
    <div class="mbody">
      <div class="mkihead"><div class="tiles">${i.list[0].folders.slice(0, 4).map((f, n) => `<span style="${f.color ? `background:${esc(f.color)}` : `--h:${(n * 61) % 360}`}">${esc(f.title)}</span>`).join('')}</div>
        <div><b>${esc(i.title)}</b><small>${i.list.length > 1 ? `${i.list.length} collections · ` : ''}${folders} folders · ${sources} sources</small><p>${esc(i.about || '')}</p></div></div>
      <div class="mkneeds ${needs.length ? 'warn' : ''}">${needs.length ? `Needs ${needs.map((x) => `<b>${esc(names[x] || x)}</b>`).join(', ')} on ${esc(data.profiles[i.profile]?.name || 'the profile')}. Folders from a missing add-on stay hidden until it is added.` : 'Nothing extra to set up.'}</div>
      <h4>Install to</h4><p class="quiet">${esc(data.profiles[i.profile]?.name || '')} · ${esc(session.email)}</p>
      <div class="mkwho">${profiles.map(([k, p]) => `<button class="mkp ${k === i.profile ? 'on' : ''}" data-mkiprofile="${esc(k)}">${face(p, 'sm')}${esc(p.name)}</button>`).join('')}</div>
      <h4>How to add the collection</h4>
      <div class="seg"><button class="${i.mode === 'merge' ? 'on' : ''}" data-mkimode="merge">Merge</button><button class="${i.mode === 'overwrite' ? 'on' : ''}" data-mkimode="overwrite">Overwrite</button></div>
      <p class="quiet">${i.mode === 'merge' ? 'Adds it and keeps everything already on the profile. If it is already there but set up differently, this version replaces it.' : 'Replaces every collection on the profile with just this.'}</p>
    </div>
    <div class="mfoot"><button class="btn wide0" data-mkigo="1">Add</button></div></div></div>`;
}

async function mkDoInstall() {
  const i = mkInstall;
  const key = i.profile;
  const p = data.profiles?.[key];
  if (!p) return toast('Pick a profile first.', true);
  const list = i.mode === 'overwrite' ? [] : collectionsOf(p);
  for (const c of clone(i.list)) {
    const at = list.findIndex((x) => x.id === c.id);
    at < 0 ? list.push(c) : (list[at] = c);
  }
  mkInstall = null;
  await change(`Installed ${i.title} on ${p.name}`, (copy) => {
    ensureProfile(copy, key).tables.person_pref['watch.collections'] = { name: 'watch.collections', value: JSON.stringify({ v: 1, list }) };
  });
}

// ── Clicks ─────────────────────────────────────────────────────────

document.addEventListener('click', (e) => {
  const t = e.target.closest('button');
  if (!t) return;
  const d = t.dataset;
  if (d.mktab) {
    mkTab = d.mktab;
    mkFind = '';
    mkPasteFor = null;
    return render();
  }
  if (d.mkfold) {
    mkOpen.has(d.mkfold) ? mkOpen.delete(d.mkfold) : mkOpen.add(d.mkfold);
    return render();
  }
  if (d.mkpaste) {
    mkPasteFor = d.mkpaste;
    return render().then(() => {
      $('#mkLink')?.scrollIntoView({ block: 'center', behavior: 'smooth' });
      $('#mkLink')?.focus();
    });
  }
  if (d.mkcol) {
    const c = clone(MARKET_COLLECTIONS.find((x) => x.id === d.mkcol));
    delete c.about;
    return mkOpenInstall(c.title, [c], c.about || '');
  }
  if (d.mkshared) {
    return mkLoad().then(async (j) => {
      const e = (j.collections || [])[Number(d.mkshared)];
      const list = e && (await mkColFile(e.file));
      if (!list) return toast('That collection did not load.', true);
      return mkOpenInstall(e.title, clone(list), e.about || '');
    });
  }
  if (d.mkcolimport) return mkImport($('#mkColLink')?.value || '');
  if (d.mkimode) {
    mkInstall.mode = d.mkimode;
    return render();
  }
  if (d.mkiprofile) {
    mkInstall.profile = d.mkiprofile;
    return render();
  }
  if (d.mkiclose) {
    mkInstall = null;
    return render();
  }
  if (d.mkigo) return mkDoInstall();
  if (d.mkbadgelink) return mkBadgeFrom($('#mkBadgeLink')?.value || '');
  if (d.mkstep) {
    step = Number(d.mkstep);
    return render();
  }
  if (d.mkver) {
    const [id, i] = d.mkver.split(':');
    mkVersion[id] = Number(i);
    return render();
  }
  if (d.mkbadgeoff) {
    return change("Badges: Vesper's own", (copy) => {
      copy.prefs ||= {};
      copy.prefs['addons.badges'] = '';
    });
  }
  if (d.mkbadge) {
    return mkSet(d.mkbadge).then((set) => {
      if (!set) return toast('That set did not load. Try again in a moment.', true);
      return change(`Badges: ${d.name}`, (copy) => {
        copy.prefs ||= {};
        copy.prefs['addons.badges'] = set.text;
        copy.prefs['addons.badges_on'] = '1';
      });
    });
  }
});

// A badge set from a link or pasted JSON, checked the way the app reads it.
async function mkBadgeFrom(t) {
  t = t.trim();
  if (!t) return toast('Paste a link to a badge set, or the JSON.', true);
  let json = t;
  if (/^https?:\/\//i.test(t)) {
    try {
      const r = await fetch(t);
      if (!r.ok) return toast(`That link answered ${r.status}.`, true);
      json = await r.text();
    } catch {
      return toast('That site does not let a web page read it. Paste the JSON itself, or the link in Vesper: Settings → Look → Badges.', true);
    }
  }
  let n = 0;
  try {
    const j = JSON.parse(json);
    const list = Array.isArray(j) ? j : j?.badges || j?.filters;
    n = (list || []).filter((x) => (x?.pattern || x?.match || x?.regex) && (x?.label || x?.name || x?.text)).length;
  } catch {
    n = 0;
  }
  if (!n) return toast('No badge in it has a pattern and a label.', true);
  return change(`Badges: your own set (${n})`, (copy) => {
    copy.prefs ||= {};
    copy.prefs['addons.badges'] = json;
    copy.prefs['addons.badges_on'] = '1';
  });
}

document.addEventListener('change', (e) => {
  if (e.target.id !== 'mkColFile' || !e.target.files?.[0]) return;
  e.target.files[0].text().then(mkImportText);
  e.target.value = '';
});

document.addEventListener('input', (e) => {
  if (e.target.id !== 'mkFind') return;
  mkFind = e.target.value;
  const at = e.target.selectionStart;
  render().then(() => {
    const f = $('#mkFind');
    f?.focus();
    f?.setSelectionRange(at, at);
  });
});
