/* Static KB: mobile navigation and local full-text search. */
(() => {
  'use strict';
  const root = document.documentElement;
  const $ = id => document.getElementById(id);
  const sidebar = $('kb-sidebar'), menu = $('kb-menu-toggle'), dialog = $('kb-search');
  const input = $('kb-query'), category = $('kb-category'), status = $('kb-search-status'), results = $('kb-results');
  if (![sidebar, menu, dialog, input, category, status, results].every(Boolean)) return;
  root.classList.add('kb-enhanced');
  const mobile = matchMedia('(max-width: 800px)');
  function setMenu(open, focus = false) {
    root.dataset.menuOpen = String(open);
    menu.setAttribute('aria-expanded', String(open));
    menu.setAttribute('aria-label', open ? 'Zamknij menu rozdziałów' : 'Otwórz menu rozdziałów');
    if (focus && mobile.matches) menu.focus();
  }
  setMenu(false);
  menu.addEventListener('click', () => setMenu(root.dataset.menuOpen !== 'true'));
  mobile.addEventListener('change', () => setMenu(false));
  sidebar.addEventListener('click', e => { if (e.target.closest('a')) setMenu(false); });
  document.addEventListener('pointerdown', e => {
    if (root.dataset.menuOpen === 'true' && !sidebar.contains(e.target) && !menu.contains(e.target)) setMenu(false);
  });
  document.addEventListener('keydown', e => {
    if (e.key === 'Escape' && !dialog.open && root.dataset.menuOpen === 'true') {
      e.preventDefault(); setMenu(false, true);
    }
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
      e.preventDefault(); openSearch();
    }
  });
  let returnFocus;
  function openSearch() {
    if (dialog.open) { input.focus(); return; }
    returnFocus = document.activeElement;
    if (sidebar.contains(returnFocus) && mobile.matches) returnFocus = menu;
    setMenu(false);
    dialog.showModal();
    input.focus(); input.select();
    void runSearch();
  }
  document.querySelectorAll('.kb-search-trigger').forEach(b => b.addEventListener('click', openSearch));
  dialog.addEventListener('close', () => {
    if (returnFocus instanceof HTMLElement) returnFocus.focus();
  });
  dialog.addEventListener('click', e => {
    if (e.target !== dialog) return;
    const r = dialog.getBoundingClientRect();
    if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) dialog.close();
  });
  results.addEventListener('click', e => { if (e.target.closest('a')) dialog.close(); });

  // One lazy static request per page; queries never leave the browser.
  let indexPromise;
  const normalize = v => String(v).normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().replace(/ł/g, 'l');
  function loadIndex() {
    if (!indexPromise) indexPromise = fetch('search-index.json', { cache: 'no-cache' })
      .then(r => { if (!r.ok) throw new Error('Index HTTP ' + r.status); return r.json(); })
      .then(data => {
        if (data.version !== 1 || !Array.isArray(data.entries)) throw new Error('Invalid index');
        return data.entries.map(row => ({ ...row,
          titleKey: normalize(row.chapter + ' ' + row.heading),
          headingKey: normalize(row.heading),
          textKey: normalize(row.text), categoryKey: normalize(row.category)
        }));
      }).catch(e => { indexPromise = undefined; throw e; });
    return indexPromise;
  }
  function findMatches(index, raw, selectedCategory) {
    const phrase = normalize(raw.trim());
    const terms = [...new Set(phrase.split(/\s+/).filter(Boolean))].slice(0, 12);
    if (!terms.length) return [];
    const matches = [];
    for (const row of index) {
      if (selectedCategory && row.category !== selectedCategory) continue;
      const all = row.titleKey + ' ' + row.categoryKey + ' ' + row.textKey;
      if (!terms.every(t => all.includes(t))) continue;
      let score = (row.headingKey.includes(phrase) ? 35 : 0) +
        (row.titleKey.includes(phrase) ? 12 : 0) + (row.textKey.includes(phrase) ? 6 : 0);
      for (const term of terms) {
        score += row.headingKey.includes(term) ? 12 : row.titleKey.includes(term) ? 6 : 0;
        if (row.textKey.includes(term)) score += 2;
      }
      matches.push({ row, score });
    }
    matches.sort((a,b) => b.score-a.score || a.row.chapter.localeCompare(b.row.chapter,'pl') ||
      a.row.heading.localeCompare(b.row.heading,'pl'));
    const seen = new Set();
    return matches.filter(({row}) => { if(seen.has(row.url)) return false; seen.add(row.url); return true; }).map(x => x.row);
  }
  function snippet(row, raw) {
    const offsets = normalize(raw).split(/\s+/).filter(Boolean).map(t => row.textKey.indexOf(t)).filter(n => n >= 0);
    let start = Math.max(0, (offsets.length ? Math.min(...offsets) : 0) - 70);
    if (start > 0) {
      const space = row.text.lastIndexOf(' ', start);
      if (space >= Math.max(0, start - 24)) start = space + 1;
    }
    const end = Math.min(row.text.length, start + 210);
    return (start ? '…' : '') + row.text.slice(start, end).trim() + (end < row.text.length ? '…' : '');
  }
  function render(rows, raw) {
    results.replaceChildren();
    for (const row of rows.slice(0,30)) {
      if (!/^[a-z0-9-]+\.html(?:#[^\s]*)?$/i.test(row.url)) continue;
      const li = document.createElement('li'), a = document.createElement('a');
      a.href = row.url;
      const meta = document.createElement('small'), title = document.createElement('strong'), excerpt = document.createElement('p');
      meta.textContent = row.category + ' · ' + row.chapter;
      title.textContent = row.heading;
      excerpt.textContent = snippet(row, raw);
      a.append(meta,title,excerpt); li.append(a); results.append(li);
    }
  }
  let sequence = 0, timer;
  async function runSearch() {
    const ticket = ++sequence, raw = input.value.trim(), selectedCategory = category.value;
    if (raw.length < 2) { status.textContent = 'Wpisz co najmniej 2 znaki.'; results.replaceChildren(); return; }
    status.textContent = 'Przeszukuję bazę wiedzy…';
    try {
      const index = await loadIndex();
      if (ticket !== sequence) return;
      const rows = findMatches(index, raw, selectedCategory);
      render(rows, raw);
      status.textContent = rows.length ? 'Wyniki: ' + rows.length + (rows.length > 30 ? ' · pokazano pierwsze 30' : '') :
        'Brak wyników. Spróbuj innego hasła lub zmień sekcję.';
    } catch (e) {
      if (ticket !== sequence) return;
      results.replaceChildren();
      status.textContent = location.protocol === 'file:' ?
        'Wygeneruj indeks poleceniem python3 scripts/build-search-index.py i uruchom python3 -m http.server 8000.' :
        'Nie udało się pobrać indeksu. Zmień zapytanie, aby spróbować ponownie.';
      console.warn('Knowledge base search:', e.message);
    }
  }
  function scheduleSearch() {
    sequence++; clearTimeout(timer);
    timer = setTimeout(() => { void runSearch(); }, 120);
  }
  input.addEventListener('input', scheduleSearch);
  category.addEventListener('change', scheduleSearch);
  function revealHash() {
    if (!location.hash) return;
    let id;
    try { id = decodeURIComponent(location.hash.slice(1)); } catch { return; }
    const target = document.getElementById(id);
    if (!target) return;
    let expanded = false;
    for (let node = target.parentElement; node; node = node.parentElement) {
      if (node.tagName === 'DETAILS' && !node.open) { node.open = true; expanded = true; }
    }
    if (expanded) requestAnimationFrame(() => target.scrollIntoView({block:'start'}));
  }
  addEventListener('hashchange', revealHash);
  revealHash();
})();
