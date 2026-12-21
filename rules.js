const RULES_URL = new URL('./docs/fauxlore.md?v=battle-icon-expiry-20261221', import.meta.url);
const LIBRARIES = [
  ['marked', 'assets/vendor/marked.umd.js'],
  ['DOMPurify', 'assets/vendor/purify.min.js']
];
const STORAGE_KEY = 'fauxlore-rules-chapter';
const SEARCH_MIN = 2;
let rendererPromise;

function loadScript(globalName, source) {
  if (window[globalName]) return Promise.resolve(window[globalName]);
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = source;
    script.async = true;
    script.onload = () => window[globalName]
      ? resolve(window[globalName])
      : reject(new Error('Не удалось открыть библиотеку чтения правил.'));
    script.onerror = () => reject(new Error('Не удалось загрузить библиотеку чтения правил.'));
    document.head.append(script);
  });
}

function getRenderer() {
  if (!rendererPromise) {
    rendererPromise = Promise.all(LIBRARIES.map(([name, source]) => loadScript(name, source)))
      .then(([marked, purifier]) => markdown => purifier.sanitize(marked.parse(markdown, { gfm: true }), { USE_PROFILES: { html: true } }))
      .catch(error => { rendererPromise = null; throw error; });
  }
  return rendererPromise;
}

function splitChapters(markdown) {
  const headings = [...markdown.matchAll(/^## (.+)$/gm)]
    .filter(heading => heading[1].trim() !== 'Содержание');
  if (!headings.length) throw new Error('В документе не найдены главы правил.');
  const pages = [{ key: 'overview', title: 'Обзор', markdown: markdown.slice(0, headings[0].index).trim() }];
  headings.forEach((heading, index) => {
    const end = headings[index + 1]?.index ?? markdown.length;
    const title = heading[1].trim();
    pages.push({ key: slug(title), title, markdown: markdown.slice(heading.index, end).trim() });
  });
  return pages;
}

function slug(text) {
  return String(text).toLocaleLowerCase('ru-RU')
    .replace(/[^\p{L}\p{N}_\- ]/gu, '')
    .replace(/\s+/g, '-');
}

// Поиск сравнивает текст без разметки: ё и е считаются одной буквой, регистр не важен.
function normalize(text) {
  return String(text).toLocaleLowerCase('ru-RU').replace(/ё/g, 'е');
}

function plainText(markdown) {
  return markdown
    .replace(/!\[[^\]]*\]\([^)]*\)/g, ' ')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/<[^>]+>/g, ' ')
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/[|`*_>#~]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

// Раздел внутри главы: заголовок плюс его текст. Нужен, чтобы результат вёл
// к конкретному подразделу, а не только к началу главы.
function pageSections(page) {
  if (page.sections) return page.sections;
  const sections = [];
  let current = { title: page.title, slug: '', lines: [] };
  for (const line of page.markdown.split('\n')) {
    const heading = line.match(/^(#{2,4})\s+(.+?)\s*$/);
    if (heading) {
      sections.push(current);
      const title = heading[2].trim();
      current = { title, slug: slug(title), lines: [] };
    } else {
      current.lines.push(line);
    }
  }
  sections.push(current);
  page.sections = sections
    .map(section => ({ ...section, text: plainText(section.lines.join('\n')) }))
    .filter(section => section.text.length > 0 && section.title !== 'Содержание');
  return page.sections;
}

function plural(count, one, few, many) {
  const a = Math.abs(count) % 100, b = a % 10;
  if (a > 10 && a < 20) return many;
  if (b > 1 && b < 5) return few;
  if (b === 1) return one;
  return many;
}

function rememberedChapter() {
  try { return sessionStorage.getItem(STORAGE_KEY) || 'overview'; }
  catch { return 'overview'; }
}

function rememberChapter(key) {
  try { sessionStorage.setItem(STORAGE_KEY, key); }
  catch { /* Reading still works when storage is unavailable. */ }
}

// Подсветка найденного в тексте статьи: оборачивает совпадения в <mark>.
function highlightMatches(root, query) {
  const needle = query.trim();
  if (!needle) return 0;
  const pattern = new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'gi');
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
    acceptNode(node) {
      if (!node.nodeValue.trim()) return NodeFilter.FILTER_REJECT;
      if (node.parentElement && node.parentElement.closest('mark,script,style')) return NodeFilter.FILTER_REJECT;
      pattern.lastIndex = 0;
      return pattern.test(node.nodeValue) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;
    }
  });
  const nodes = [];
  while (walker.nextNode()) nodes.push(walker.currentNode);
  for (const node of nodes) {
    const fragment = document.createDocumentFragment();
    const value = node.nodeValue;
    let last = 0, match;
    pattern.lastIndex = 0;
    while ((match = pattern.exec(value))) {
      if (match[0].length === 0) { pattern.lastIndex += 1; continue; }
      fragment.append(value.slice(last, match.index));
      const mark = document.createElement('mark');
      mark.className = 'rules-match';
      mark.textContent = match[0];
      fragment.append(mark);
      last = match.index + match[0].length;
    }
    fragment.append(value.slice(last));
    node.replaceWith(fragment);
  }
  return nodes.length;
}

export async function renderRules(host) {
  host.innerHTML = `<section class="rules-reader">
    <form class="rules-search" role="search">
      <input class="rules-search-input" type="search" placeholder="Поиск по правилам" aria-label="Поиск по правилам" autocomplete="off" spellcheck="false">
      <select class="rules-search-scope" aria-label="Где искать">
        <option value="all">Все разделы</option>
        <option value="current">Текущий раздел</option>
      </select>
      <span class="rules-search-status" role="status" aria-live="polite"></span>
    </form>
    <div class="rules-results" hidden></div>
    <div class="rules-reader-layout">
      <nav class="rules-reader-nav" aria-label="Главы правил"></nav>
      <label class="rules-reader-picker"><span>Раздел правил</span><select aria-label="Раздел правил"></select></label>
      <article class="rules-reader-article" aria-live="polite"><p>Загружаю правила…</p></article>
    </div>
  </section>`;
  const nav = host.querySelector('.rules-reader-nav');
  const picker = host.querySelector('.rules-reader-picker select');
  const article = host.querySelector('.rules-reader-article');
  const layout = host.querySelector('.rules-reader-layout');
  const resultsHost = host.querySelector('.rules-results');
  const searchInput = host.querySelector('.rules-search-input');
  const searchScope = host.querySelector('.rules-search-scope');
  const searchStatus = host.querySelector('.rules-search-status');
  let pages = [];
  let currentKey = rememberedChapter();
  let requestId = 0;
  let searchTimer = 0;

  async function showPage(key, anchor = '', highlightQuery = '') {
    const page = pages.find(item => item.key === key) || pages[0];
    if (!page) return;
    currentKey = page.key;
    rememberChapter(currentKey);
    nav.querySelectorAll('button').forEach(button => {
      const selected = button.dataset.chapter === currentKey;
      button.classList.toggle('active', selected);
      if (selected) button.setAttribute('aria-current', 'page');
      else button.removeAttribute('aria-current');
    });
    picker.value = currentKey;
    const renderMarkdown = await getRenderer();
    if (!host.isConnected || currentKey !== page.key) return;
    const template = document.createElement('template');
    template.innerHTML = renderMarkdown(page.markdown);
    const used = new Map();
    template.content.querySelectorAll('h1,h2,h3,h4,h5').forEach(heading => {
      const base = slug(heading.textContent);
      const count = used.get(base) || 0;
      used.set(base, count + 1);
      heading.id = `rules-${base}${count ? '-' + count : ''}`;
    });
    template.content.querySelectorAll('table').forEach(table => {
      const wrap = document.createElement('div');
      wrap.className = 'rules-table-wrap';
      table.before(wrap);
      wrap.append(table);
    });
    template.content.querySelectorAll('a[href]').forEach(link => {
      if (/^https?:/i.test(link.getAttribute('href') || '')) {
        link.target = '_blank';
        link.rel = 'noopener noreferrer';
      }
    });
    article.replaceChildren(template.content.cloneNode(true));
    const marks = highlightQuery ? highlightMatches(article, highlightQuery) : 0;
    if (anchor) {
      const heading = [...article.querySelectorAll('[id]')].find(node => node.id === `rules-${anchor}`);
      heading?.scrollIntoView({ block: 'start' });
    } else if (marks) {
      article.querySelector('.rules-match')?.scrollIntoView({ block: 'center' });
    } else host.closest('.app-page')?.scrollTo({ top: 0 });
  }

  function showLayout() {
    resultsHost.hidden = true;
    resultsHost.replaceChildren();
    layout.hidden = false;
    searchStatus.textContent = '';
  }

  function showResults(results, total, query) {
    layout.hidden = true;
    resultsHost.hidden = false;
    resultsHost.replaceChildren();
    if (!results.length) {
      const empty = document.createElement('p');
      empty.className = 'hint';
      empty.textContent = 'Ничего не найдено. Попробуйте другой запрос или смените область поиска.';
      resultsHost.append(empty);
      searchStatus.textContent = '0 совпадений';
      return;
    }
    for (const item of results) {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'rules-result';
      const title = document.createElement('span');
      title.className = 'rules-result-chapter';
      title.textContent = item.section.title === item.page.title ? item.page.title : `${item.page.title} · ${item.section.title}`;
      const snippet = document.createElement('span');
      snippet.className = 'rules-result-snippet';
      const text = item.section.text;
      const start = Math.max(0, item.index - 60);
      const end = Math.min(text.length, item.index + query.length + 90);
      let fragment = text.slice(start, end).trim();
      if (start > 0) fragment = fragment.replace(/^\S+\s*/, '… ');
      if (end < text.length) fragment = `${fragment} …`;
      const at = normalize(fragment).indexOf(normalize(query));
      if (at >= 0) {
        snippet.append(document.createTextNode(fragment.slice(0, at)));
        const mark = document.createElement('mark');
        mark.textContent = fragment.slice(at, at + query.length);
        snippet.append(mark);
        snippet.append(document.createTextNode(fragment.slice(at + query.length)));
      } else {
        snippet.textContent = fragment;
      }
      button.append(title, snippet);
      button.addEventListener('click', () => {
        showLayout();
        void showPage(item.page.key, item.section.slug, query);
      });
      resultsHost.append(button);
    }
    searchStatus.textContent = `${total} ${plural(total, 'совпадение', 'совпадения', 'совпадений')}`;
  }

  function runSearch() {
    const query = searchInput.value.trim();
    if (query.length < SEARCH_MIN) { showLayout(); return; }
    const needle = normalize(query);
    const pool = searchScope.value === 'current'
      ? pages.filter(page => page.key === currentKey)
      : pages;
    const results = [];
    let total = 0;
    for (const page of pool) {
      for (const section of pageSections(page)) {
        const haystack = normalize(section.text);
        let index = haystack.indexOf(needle);
        if (index < 0) continue;
        let count = 0;
        while (index >= 0) {
          count += 1;
          index = haystack.indexOf(needle, index + needle.length);
        }
        total += count;
        results.push({ page, section, index: haystack.indexOf(needle), count });
        if (results.length >= 60) break;
      }
      if (results.length >= 60) break;
    }
    showResults(results, total, query);
  }

  searchInput.addEventListener('input', () => {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(runSearch, 180);
  });
  searchInput.addEventListener('search', () => { if (!searchInput.value.trim()) showLayout(); });
  searchInput.addEventListener('keydown', event => {
    if (event.key === 'Escape') { searchInput.value = ''; showLayout(); }
  });
  searchScope.addEventListener('change', () => { if (searchInput.value.trim().length >= SEARCH_MIN) runSearch(); });

  function populateNavigation() {
    nav.replaceChildren();
    picker.replaceChildren();
    pages.forEach(page => {
      const button = document.createElement('button');
      button.type = 'button';
      button.dataset.chapter = page.key;
      button.textContent = page.title;
      button.addEventListener('click', () => void showPage(page.key));
      nav.append(button);
      picker.add(new Option(button.textContent, page.key));
    });
    picker.onchange = () => void showPage(picker.value);
  }

  async function load() {
    const id = ++requestId;
    if (!pages.length) article.innerHTML = '<p>Загружаю правила…</p>';
    try {
      const response = await fetch(RULES_URL, { cache: 'no-store' });
      if (!response.ok) throw new Error(`Не удалось загрузить правила: HTTP ${response.status}`);
      const markdown = await response.text();
      if (!host.isConnected || id !== requestId) return;
      pages = splitChapters(markdown);
      populateNavigation();
      await showPage(currentKey);
    } catch (error) {
      if (host.isConnected && id === requestId) {
        article.replaceChildren();
        const message = document.createElement('p');
        message.textContent = error.message || 'Не удалось открыть правила.';
        article.append(message);
      }
    }
  }

  article.addEventListener('click', event => {
    const link = event.target.closest('a[href^="#"]');
    if (!link) return;
    const anchor = decodeURIComponent(link.getAttribute('href').slice(1));
    const page = pages.find(item => item.key === anchor);
    if (page) {
      event.preventDefault();
      void showPage(page.key);
      return;
    }
    const heading = [...article.querySelectorAll('[id]')].find(node => node.id === `rules-${anchor}`);
    if (heading) {
      event.preventDefault();
      heading.scrollIntoView({ block: 'start' });
    }
  });
  await load();
}
