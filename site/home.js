// Vesper Setup, Home: the profile's Movies & Shows Home as the app lays it
// out, collections and rows in one order, edited right there: move, hide,
// rename, then Save. Runs after app.js and market.js and uses their state.
//
// The app keeps this order in watch.rows (see lib/core/addons/watch_rows.dart):
// a row is "<add-on's manifest id> <type> <catalog id>", the same add-on set up
// twice is "<id>#2", and a collection is "collection:<id>".

let homeEd = null; // { profile, items: [{ k, kind, title, sub, hidden, rename, ... }], base }
const homeStrips = new Map(); // row key → Promise of posters

// Every row the app would show, in add-on order, with its shared key.
async function homeRows(p) {
  const out = [];
  const seen = {};
  const addons = Object.values(p.addons || {}).sort((a, b) => (a.pos || 0) - (b.pos || 0));
  for (const a of addons) {
    const m = a.link === VESPER_CATALOG ? { id: VC, name: 'Vesper Catalog' } : await manifestOf(a.link);
    if (!m?.id) continue;
    const n = (seen[m.id] = (seen[m.id] || 0) + 1);
    const sid = n === 1 ? m.id : `${m.id}#${n}`;
    if (a.enabled === 0) continue;
    const catalogs = a.link === VESPER_CATALOG ? VC_CATALOGS.map(([type, id, name]) => ({ type, id, name })) : m.catalogs || [];
    for (const c of catalogs) {
      if ((c.extra || []).some((e) => e.isRequired && e.name !== 'search' && e.name !== 'skip') || (c.extraRequired || []).some((x) => x !== 'search' && x !== 'skip')) continue;
      out.push({ k: `${sid} ${c.type} ${c.id}`, kind: 'row', title: c.name || c.type, own: c.name || c.type, addon: m.name, link: a.link, c });
    }
  }
  return out;
}

function homePlan(p) {
  const pref = (n) => p?.tables?.person_pref?.[n]?.value;
  let plan = { order: [], hidden: [] };
  let names = {};
  try {
    plan = { order: [], hidden: [], ...JSON.parse(pref('watch.rows') || '{}') };
  } catch {}
  try {
    names = JSON.parse(pref('watch.row_names') || '{}') || {};
  } catch {}
  return { plan, names };
}

async function homeStart(key) {
  const p = data.profiles[key];
  const { plan, names } = homePlan(p);
  const rows = await homeRows(p);
  const cols = collectionsOf(p).map((c) => ({ k: `collection:${c.id}`, kind: 'col', title: c.title, hidden: !!c.hidden, col: c }));
  const hidden = new Set(plan.hidden);
  for (const r of rows) {
    r.hidden = hidden.has(r.k);
    if (names[r.k]) r.rename = names[r.k];
  }
  // As the app ranks them: placed ones by place, unplaced collections first,
  // unplaced rows last, each keeping its own order.
  const all = [...cols.map((x, i) => [x, plan.order.indexOf(x.k), -1000 + i]), ...rows.map((x, i) => [x, plan.order.indexOf(x.k), 100000 + i])];
  const items = all.map(([x, at, dflt], i) => ({ x, r: at < 0 ? dflt : at, i })).sort((a, b) => a.r - b.r || a.i - b.i).map((e) => e.x);
  const known = new Set(items.map((x) => x.k));
  homeEd = { profile: key, items, base: JSON.stringify(items.map(homeSig)), keep: { order: plan.order.filter((k) => !known.has(k)), hidden: plan.hidden.filter((k) => !known.has(k)) } };
}

const homeSig = (x) => [x.k, !!x.hidden, x.rename || ''];
const homeChanges = () => {
  if (!homeEd) return 0;
  const base = JSON.parse(homeEd.base);
  const now = homeEd.items.map(homeSig);
  let n = 0;
  now.forEach((s, i) => {
    if (JSON.stringify(s) !== JSON.stringify(base[i])) n++;
  });
  return n;
};

// ── Posters for a row ───────────────────────────────────────────────

// Vesper Catalog's rows are made in the app; the plainer ones are asked of
// TMDB here, with the account's key, so the page shows what Home will.
const HOME_TMDB = { 'vc.trending': (m) => `/trending/${m}/week`, 'vc.popular': (m) => `/${m}/popular`, 'vc.top': (m) => `/${m}/top_rated`, 'vc.cinemas': () => '/movie/now_playing', 'vc.soon': () => '/movie/upcoming', 'vc.today': () => '/tv/airing_today', 'vc.week': () => '/tv/on_the_air' };

function homeStrip(r) {
  if (!homeStrips.has(r.k)) {
    let got;
    if (r.link === VESPER_CATALOG) {
      const path = HOME_TMDB[r.c.id]?.(r.c.type === 'movie' ? 'movie' : 'tv');
      const key = data.keys?.tmdb;
      got = path && key
        ? fetch(`https://api.themoviedb.org/3${path}?api_key=${encodeURIComponent(key)}`).then((x) => (x.ok ? x.json() : null)).then((j) => (j?.results || []).filter((t) => t.poster_path).slice(0, 18).map((t) => ({ name: t.title || t.name, poster: `https://image.tmdb.org/t/p/w342${t.poster_path}`, year: (t.release_date || t.first_air_date || '').slice(0, 4) }))).catch(() => [])
        : Promise.resolve(null);
    } else {
      got = catalogOf(r.link, r.c).then((l) => l.slice(0, 18).map((m) => ({ name: m.name, poster: m.poster, year: m.releaseInfo || m.year || '' })));
    }
    homeStrips.set(r.k, got);
  }
  return homeStrips.get(r.k);
}

function homeFill() {
  for (const el of document.querySelectorAll('[data-strip]')) {
    const r = homeEd?.items.find((x) => x.k === el.dataset.strip);
    if (!r || el.dataset.done) continue;
    el.dataset.done = '1';
    homeStrip(r).then((list) => {
      if (list === null) {
        el.innerHTML = `<p class="quiet hnote">${data.keys?.tmdb ? 'Made in the app: it shows there.' : 'Add a TMDB key on API keys to see this row here.'}</p>`;
      } else if (!list.length) {
        el.innerHTML = '<p class="quiet hnote">This list gave nothing just now.</p>';
      } else {
        el.innerHTML = list.map((m) => `<div class="hp"><div class="pimg" style="${m.poster ? `background-image:url('${esc(m.poster)}')` : ''}">${m.poster ? '' : esc(m.name)}</div><b>${esc(m.name)}</b><span>${esc(m.year)}</span></div>`).join('');
      }
    });
  }
}

// ── The page ───────────────────────────────────────────────────────

function homeTile(f, n) {
  const pic = f.cover ? `background-image:url('${esc(f.cover)}')` : f.color ? `background:${esc(f.color)}` : `--h:${(n * 47 + 20) % 360}`;
  const name = f.logo ? `<img src="${esc(f.logo)}" alt="${esc(f.title)}">` : f.hideName && f.cover ? '' : `<b>${esc(`${f.emoji ? `${f.emoji} ` : ''}${f.title}`)}</b>`;
  return `<div class="ht ${f.shape || 'landscape'} ${f.cover ? 'pic' : f.color ? '' : 'auto'}" style="${pic}">${name}</div>`;
}

async function homePage() {
  if (!picked || !data.profiles[picked]) return pickFirst('Home');
  // Untouched, it is read afresh, so add-ons or collections added since show.
  if (!homeEd || homeEd.profile !== picked || !homeChanges()) {
    const renaming = homeEd?.profile === picked ? homeEd.renaming : null;
    await homeStart(picked);
    homeEd.renaming = renaming;
  }
  const p = data.profiles[picked];
  const n = homeChanges();
  const items = homeEd.items;
  setTimeout(homeFill, 0);
  const icon = (d) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="${d}"/></svg>`;
  const eye = (on) => icon(on ? 'M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z' : 'M3 3l18 18M10.6 5.1A10 10 0 0 1 12 5c6 0 10 7 10 7a17 17 0 0 1-3 3.6M6.6 6.6A17 17 0 0 0 2 12s4 7 10 7a9.6 9.6 0 0 0 4.4-1.1M9.9 9.9a3 3 0 0 0 4.2 4.2');
  const rows = items.map((x, i) => {
    const head = `<div class="hh" draggable="true" data-hdrag="${i}"><span class="hn">${String(i + 1).padStart(2, '0')}</span><span class="grip" title="Drag to move">⠿</span>
      ${homeEd.renaming === x.k ? `<input class="t hren" id="homeRename" value="${esc(x.rename || x.own)}" data-hfor="${esc(x.k)}"><button class="btn small" data-hrensave="${i}">Done</button>` : `<b class="ht1">${esc(x.kind === 'row' ? x.rename || x.title : x.title.replace(/[‎‏]/g, '').trim() || '')}</b>${x.rename ? '<em class="tag">Renamed</em>' : ''}`}
      <span class="hs">${x.kind === 'col' ? `Collection · ${x.col.folders.length} folders` : esc(x.addon)}</span>
      ${x.kind === 'row' ? `<button class="hb" title="Rename" data-hren="${i}">${icon('M4 20h4L19 9l-4-4L4 16zM14 6l4 4')}</button>` : ''}
      <button class="hb ${x.hidden ? 'off' : ''}" title="${x.hidden ? 'Show on Home' : 'Hide on Home'}" data-heye="${i}">${eye(!x.hidden)}</button><i class="hsep"></i>
      <button class="hb" title="Move to the top" data-hmove="${i}" data-to="top" ${i === 0 ? 'disabled' : ''}>${icon('M5 4h14M12 20V9M7 13l5-5 5 5')}</button>
      <button class="hb" title="Move up" data-hmove="${i}" data-to="-1" ${i === 0 ? 'disabled' : ''}>${icon('M6 15l6-6 6 6')}</button>
      <button class="hb" title="Move down" data-hmove="${i}" data-to="1" ${i === items.length - 1 ? 'disabled' : ''}>${icon('M6 9l6 6 6-6')}</button></div>`;
    const body = x.kind === 'col'
      ? `<div class="hstrip tiles">${x.col.folders.map(homeTile).join('') || '<p class="quiet hnote">No folders yet.</p>'}</div>`
      : `<div class="hstrip" data-strip="${esc(x.k)}"><p class="quiet hnote">Loading…</p></div>`;
    return `<section class="hrow ${x.hidden ? "off" : ""}" data-hdrop="${i}">${head}${body}</section>`;
  }).join('');
  const profiles = Object.entries(data.profiles || {});
  return `<div class="homeed"><div class="hbar">
      <div class="mkwho">${profiles.map(([k, q]) => `<button class="mkp ${k === picked ? 'on' : ''}" data-hpick="${esc(k)}">${face(q, 'sm')}${esc(q.name)}</button>`).join('')}</div>
      <span class="grow"></span><em class="editing">Editing</em><span class="quiet">${n ? `${n} change${n === 1 ? '' : 's'}` : 'No changes yet'}</span>
      <button class="btn ghost small" data-hstyle="1">Poster style</button>
      <button class="btn ghost small" data-hadd="1">Add rows</button>
      <button class="btn ghost small" data-hcancel="1" ${n ? '' : 'disabled'}>Cancel</button>
      <button class="btn small" data-hsave="1" ${n ? '' : 'disabled'}>Save</button></div>
    <div class="hlist">${rows || `<p class="lead">Nothing on ${esc(p.name)}'s Home yet. Add a catalog add-on, or a collection, from the Marketplace.</p>`}</div>
    <p class="quiet hfoot">Continue watching stays at the top on every device. Changes reach Vesper at its next sync.</p></div>`;
}

// ── What a click does ──────────────────────────────────────────────

function homeMove(from, to) {
  const l = homeEd.items;
  if (to < 0 || to >= l.length || from === to) return;
  l.splice(to, 0, l.splice(from, 1)[0]);
}

async function homeSave() {
  const ed = homeEd;
  const key = ed.profile;
  const items = ed.items;
  const order = [...items.map((x) => x.k), ...ed.keep.order];
  const hidden = [...items.filter((x) => x.kind === 'row' && x.hidden).map((x) => x.k), ...ed.keep.hidden];
  const names = Object.fromEntries(items.filter((x) => x.kind === 'row' && x.rename).map((x) => [x.k, x.rename]));
  const list = items.filter((x) => x.kind === 'col').map((x) => ({ ...x.col, hidden: x.hidden || undefined, title: x.col.title }));
  for (const c of list) if (!c.hidden) delete c.hidden;
  homeEd = null;
  await change(`Saved ${data.profiles[key]?.name || ''}'s Home`, (copy) => {
    const pp = ensureProfile(copy, key).tables.person_pref;
    pp['watch.rows'] = { name: 'watch.rows', value: JSON.stringify({ order, hidden }) };
    pp['watch.row_names'] = { name: 'watch.row_names', value: JSON.stringify(names) };
    pp['watch.collections'] = { name: 'watch.collections', value: JSON.stringify({ v: 1, list }) };
  });
}

document.addEventListener('click', (e) => {
  const t = e.target.closest('button');
  if (!t || !homeEd) return;
  const d = t.dataset;
  const l = homeEd.items;
  if (d.heye) {
    l[Number(d.heye)].hidden = !l[Number(d.heye)].hidden;
    return render();
  }
  if (d.hmove) {
    const i = Number(d.hmove);
    homeMove(i, d.to === 'top' ? 0 : i + Number(d.to));
    return render();
  }
  if (d.hren) {
    homeEd.renaming = l[Number(d.hren)].k;
    return render().then(() => $('#homeRename')?.select());
  }
  if (d.hrensave) return homeRenameDone();
  if (d.hpick) {
    if (homeChanges() && !confirm('Leave without saving these changes?')) return;
    picked = d.hpick;
    localStorage.setItem(PICKED, picked);
    homeEd = null;
    return render();
  }
  if (d.hcancel) {
    homeEd = null;
    return render();
  }
  if (d.hsave) return homeSave();
  if (d.hstyle) {
    page = 'profile';
    profTab = 'settings';
    return render();
  }
  if (d.hadd) {
    page = 'market';
    mkTab = 'catalogues';
    return render();
  }
});

function homeRenameDone() {
  const el = $('#homeRename');
  const x = homeEd?.items.find((i) => i.k === homeEd.renaming);
  if (el && x) {
    const v = el.value.trim();
    x.rename = v && v !== x.own ? v : undefined;
  }
  homeEd.renaming = null;
  return render();
}

document.addEventListener('keydown', (e) => {
  if (e.target.id !== 'homeRename') return;
  if (e.key === 'Enter') homeRenameDone();
  if (e.key === 'Escape') {
    homeEd.renaming = null;
    render();
  }
});

let homeDragging = null;
document.addEventListener('dragstart', (e) => {
  homeDragging = e.target.closest?.('[data-hdrag]')?.dataset.hdrag ?? null;
});
document.addEventListener('dragover', (e) => {
  if (homeDragging !== null && e.target.closest?.('[data-hdrop]')) e.preventDefault();
});
document.addEventListener('drop', (e) => {
  const over = e.target.closest?.('[data-hdrop]')?.dataset.hdrop;
  if (homeDragging !== null && over !== undefined && over !== homeDragging) {
    e.preventDefault();
    homeMove(Number(homeDragging), Number(over));
    render();
  }
  homeDragging = null;
});
