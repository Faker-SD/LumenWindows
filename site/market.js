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
      { title: 'Subtitles', note: '', items: [
        { name: 'OpenSubtitles', about: 'Subtitles in most languages', manifest: 'https://opensubtitles-v3.strem.io/manifest.json' },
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

// Badge sets: the tags on each source in the player (Settings → Look → Badges on a device).
const MARKET_BADGES = [
  { id: 'vesper', count: 18, title: "Vesper's own", about: 'Quality, source, HDR, codec and sound, as Vesper ships them.', json: '',
    show: [['4K'], ['Remux'], ['Vision'], ['HDR'], ['Atmos'], ['Cached', '#D4A84A']] },
  { id: 'colors', count: 24, title: 'Colorful quality', about: "Vesper's badges, with the ones that matter most in color.", json: JSON.stringify([
    { pattern: '\\b(2160p|4k|uhd)\\b', label: '4K', color: '#E8B04B' },
    { pattern: '\\bremux\\b', label: 'Remux', color: '#58C4B0' },
    { pattern: '\\b(dolby ?vision|dovi|dv)\\b', label: 'Vision', color: '#B48CFF' },
    { pattern: '\\bhdr10\\+', label: 'HDR10+', color: '#FF9F5A' },
    { pattern: '\\bhdr(10)?\\b', label: 'HDR', color: '#FF9F5A' },
    { pattern: '\\batmos\\b', label: 'Atmos', color: '#8AB8FF' },
  ]), show: [['4K', '#E8B04B'], ['Remux', '#58C4B0'], ['Vision', '#B48CFF'], ['HDR', '#FF9F5A'], ['Atmos', '#8AB8FF'], ['1080p']] },
  { id: 'essentials', count: 6, title: 'Just the essentials', about: 'Only resolution, HDR and cached. Nothing else on the line.', json: JSON.stringify({ builtIn: false, badges: [
    { pattern: '\\b(2160p|4k|uhd)\\b', label: '4K' },
    { pattern: '\\b1080p\\b', label: '1080p' },
    { pattern: '\\b720p\\b', label: '720p' },
    { pattern: '\\b(dolby ?vision|dovi|dv)\\b', label: 'Vision' },
    { pattern: '\\bhdr(10\\+?)?\\b', label: 'HDR' },
    { pattern: '(\\bcached\\b|⚡|\\[\\+\\]|\\bRD\\+)', label: 'Cached', color: '#D4A84A' },
  ] }), show: [['4K'], ['1080p'], ['Vision'], ['HDR'], ['Cached', '#D4A84A']] },
  { id: 'debrid', count: 23, title: 'Debrid at a glance', about: "Which service a source is cached on, before Vesper's own badges.", json: JSON.stringify([
    { pattern: '\\[RD\\+\\]|\\bRD\\+', label: 'Real-Debrid', color: '#6FD08C' },
    { pattern: '\\[TB\\+\\]|\\bTB\\+|torbox', label: 'TorBox', color: '#B48CFF' },
    { pattern: '\\[AD\\+\\]|\\bAD\\+', label: 'AllDebrid', color: '#FFCF5A' },
    { pattern: '\\[PM\\+\\]|\\bPM\\+', label: 'Premiumize', color: '#FF7B6B' },
    { pattern: '\\[(RD|TB|AD|PM)( download)?\\]', label: 'Not cached', color: '#7D7D88' },
  ]), show: [['Real-Debrid', '#6FD08C'], ['TorBox', '#B48CFF'], ['AllDebrid', '#FFCF5A'], ['Not cached', '#7D7D88'], ['4K']] },
];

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
  const body = mkTab === 'plugins' ? mkPlugins() : mkTab === 'collections' ? mkCollections() : mkTab === 'badges' ? mkBadges() : await mkAddons((await mkLoad())[mkTab]);
  return `<div class="mk">
    <header class="mkhero"><div><div class="eyebrow">Marketplace</div><h1>Streams, catalogues, plugins, collections, badges.</h1>
    <p class="lead">Set add-ons up on their own sites, then paste the link they give you to add them to your profiles. Collections and badges install straight from here.</p>
    <div class="mktabs">${tabs.map(([id, n]) => `<button class="${mkTab === id ? 'on' : ''}" data-mktab="${id}">${n}</button>`).join('')}</div></div>
    <svg class="mkmark" viewBox="0 0 32 32"><use href="#mark"/></svg></header>
    ${mkWho()}${body}</div>`;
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

function mkCollections() {
  const p = profile();
  const mine = new Set(collectionsOf(p).map((c) => c.id));
  const q = mkFind.trim().toLowerCase();
  const list = MARKET_COLLECTIONS.filter((c) => !q || `${c.title} ${c.about} ${(MK_TAGS[c.id] || []).join(' ')} ${c.folders.map((f) => f.title).join(' ')}`.toLowerCase().includes(q));
  return `<section class="pane mkpane"><div class="mkh"><h2>Collections</h2><span class="pillcount">${MARKET_COLLECTIONS.length} collections</span></div>
    <input class="t mkfind" id="mkFind" placeholder="Search collections by name, tag or folder…" value="${esc(mkFind)}">
    <div class="mkbig">${list.map((c) => {
      const there = mine.has(c.id);
      const sources = c.folders.reduce((n, f) => n + f.sources.length, 0);
      const shot = c.folders.slice(0, 8).map((f, i) => `<span class="${i === 0 ? 'lit' : ''}" style="${f.color ? `background:${esc(f.color)}` : `--h:${(i * 47 + c.title.length * 13) % 360}`}">${esc(f.title)}</span>`).join('');
      return `<article class="mkcard"><div class="shot"><div class="lbl">${esc(c.title)}</div><div class="tiles">${shot}</div></div>
        <div class="body"><b>${esc(c.title)}</b><p>${esc(c.about || '')}</p>
        <div class="tags">${(MK_TAGS[c.id] || []).map((t) => `<span>${esc(t)}</span>`).join('')}</div>
        <div class="stats"><div><b>${c.folders.length}</b><small>Folders</small></div><div><b>${sources}</b><small>Sources</small></div><div><b>1</b><small>Add-on</small></div></div>
        <div class="needs">Needs: Vesper Catalog (built in)</div>
        <div class="row">${there ? `<span class="have">On ${esc(p?.name || 'profile')}</span><button class="btn ghost small" data-mkcol="${esc(c.id)}">Reset</button>` : `<span class="quiet">Ready to install</span><button class="btn small" data-mkcol="${esc(c.id)}">Install to profile</button>`}</div></div></article>`;
    }).join('') || '<p class="lead">Nothing matches that.</p>'}</div></section>`;
}

function mkBadges() {
  const now = data.prefs?.['addons.badges'] || '';
  const mkOwn = now !== '' && !MARKET_BADGES.some((b) => b.json === now);
  return `<section class="pane mkpane"><div class="mkh"><h2>Badges</h2><span class="quiet">The tags on each source in the player. For every profile on the account.</span></div>
    <div class="mkcols">${MARKET_BADGES.map((b) => {
      const on = now === b.json;
      return `<div class="mkcol"><div class="chips">${b.show.map(([l, c]) => `<span class="chip" style="${c ? `color:${c};border-color:${c}55;background:${c}18` : ''}">${esc(l)}</span>`).join('')}</div>
        <b>${esc(b.title)}</b><p>${esc(b.about)}</p>
        <div class="row"><span class="quiet">${b.count} badges</span>${on ? '<span class="have">In use</span>' : `<button class="btn small" data-mkbadge="${b.id}">Use these</button>`}</div></div>`;
    }).join('')}
      <div class="mkcol another"><div class="chips"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M10 13a5 5 0 0 0 7 0l3-3a5 5 0 0 0-7-7l-1 1M14 11a5 5 0 0 0-7 0l-3 3a5 5 0 0 0 7 7l1-1"/></svg></div>
        <b>Another set</b><p>Made your own, or found one somewhere else? Paste its link, or the JSON itself.${mkOwn ? ' <span class="have">Yours is in use.</span>' : ''}</p>
        <input class="t" id="mkBadgeLink" placeholder="https://…/badges.json  or  [ … ]">
        <div class="row"><span class="quiet">{"pattern","label","color"}</span><button class="btn small" data-mkbadgelink="1">Paste a link</button></div></div>
    </div></section>`;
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
    if (!profile()) return toast('Pick a profile first.', true);
    const c = clone(MARKET_COLLECTIONS.find((x) => x.id === d.mkcol));
    delete c.about;
    const list = collectionsOf(profile());
    const at = list.findIndex((x) => x.id === c.id);
    at < 0 ? list.push(c) : (list[at] = c);
    return saveCollections(list, `${at < 0 ? 'Installed' : 'Reset'} the collection ${c.title}`);
  }
  if (d.mkbadgelink) return mkBadgeFrom($('#mkBadgeLink')?.value || '');
  if (d.mkstep) {
    step = Number(d.mkstep);
    return render();
  }
  if (d.mkbadge) {
    const b = MARKET_BADGES.find((x) => x.id === d.mkbadge);
    return change(`Badges: ${b.title}`, (copy) => {
      copy.prefs ||= {};
      copy.prefs['addons.badges'] = b.json;
      copy.prefs['addons.badges_on'] = '1';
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
    const list = Array.isArray(j) ? j : j?.badges;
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
