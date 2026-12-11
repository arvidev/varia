// The shared parts of every page of the site: header, sidebar, table of
// contents, previous/next, footer, code highlighting and copy buttons.
// The pages are plain HTML; this script only adds what repeats.
(() => {
  const NAV = window.VARIA_NAV || {};
  const REPO = 'https://github.com/arvidev/varia';

  const pt = location.pathname.startsWith('/pt-BR/');
  const lang = pt ? 'pt' : 'en';
  const prefix = pt ? '/pt-BR/' : '/';
  // The path of this page without the language: '', 'docs/', 'tools/cli/'…
  const path = location.pathname.replace(/^\/pt-BR\//, '/').replace(/^\//, '').replace(/index\.html$/, '');
  const part = path.split('/')[0];
  const t = (en, ptText) => (pt ? ptText : en);
  const href = (p) => prefix + p;

  const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

  // Header
  const header = document.createElement('header');
  header.className = 'site-header';
  header.innerHTML = `
    <a class="brand" href="${href('')}"><img src="/assets/logo.svg" alt="" width="30" height="30">Varia</a>
    <nav class="site-nav" aria-label="${t('Main', 'Principal')}">
      <a href="${href('docs/')}"${part === 'docs' ? ' aria-current="page"' : ''}>${t('Docs', 'Documentação')}</a>
      <a href="${href('tools/')}"${part === 'tools' ? ' aria-current="page"' : ''}>${t('Tools', 'Ferramentas')}</a>
    </nav>
    <div class="header-end">
      <button class="menu-toggle" type="button" aria-expanded="false">${t('Menu', 'Menu')}</button>
      <a class="lang" href="${pt ? '/' + path : '/pt-BR/' + path}" hreflang="${pt ? 'en' : 'pt-BR'}"><span class="long">${pt ? 'English' : 'Português'}</span><span class="short">${pt ? 'EN' : 'PT'}</span></a>
      <a class="gh" href="${REPO}">GitHub</a>
    </div>`;
  document.body.prepend(header);

  const toggle = header.querySelector('.menu-toggle');
  if (!document.querySelector('.layout') || !NAV[part]) toggle.remove();
  toggle.addEventListener('click', () => {
    const open = document.body.classList.toggle('menu-open');
    toggle.setAttribute('aria-expanded', String(open));
  });

  // Sidebar, table of contents and previous/next, on pages with a layout
  const layout = document.querySelector('.layout');
  const article = document.querySelector('article');
  const groups = NAV[part];
  if (layout && groups) {
    const sidebar = document.createElement('nav');
    sidebar.className = 'sidebar';
    sidebar.setAttribute('aria-label', t('Pages', 'Páginas'));
    sidebar.innerHTML = groups.map((g) => `
      <h2>${g.title[lang]}</h2>
      <ul>${g.items.map((i) => `<li><a href="${href(i.path)}"${i.path === path ? ' aria-current="page"' : ''}>${i[lang]}</a></li>`).join('')}</ul>`).join('');
    layout.prepend(sidebar);

    const flat = groups.flatMap((g) => g.items);
    const at = flat.findIndex((i) => i.path === path);
    if (article && at >= 0) {
      const prev = flat[at - 1];
      const next = flat[at + 1];
      if (prev || next) {
        const pager = document.createElement('nav');
        pager.className = 'pager';
        pager.setAttribute('aria-label', t('Previous and next', 'Anterior e próxima'));
        pager.innerHTML =
          (prev ? `<a class="prev" href="${href(prev.path)}"><small>${t('Previous', 'Anterior')}</small><strong>${prev[lang]}</strong></a>` : '') +
          (next ? `<a class="next" href="${href(next.path)}"><small>${t('Next', 'Próxima')}</small><strong>${next[lang]}</strong></a>` : '');
        article.append(pager);
      }
    }
  }

  // Heading anchors and the table of contents
  if (article) {
    const used = new Set();
    const slug = (s) => {
      let id = s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '')
        .replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'section';
      while (used.has(id)) id += '-';
      used.add(id);
      return id;
    };
    const heads = [...article.querySelectorAll('h2, h3')];
    heads.forEach((h) => {
      if (!h.id) h.id = slug(h.textContent);
      else used.add(h.id);
      const a = document.createElement('a');
      a.className = 'anchor';
      a.href = '#' + h.id;
      a.setAttribute('aria-label', t('Link to this section', 'Link para esta seção'));
      a.textContent = '#';
      h.append(a);
    });
    if (layout && heads.length > 1) {
      const toc = document.createElement('nav');
      toc.className = 'toc';
      toc.setAttribute('aria-label', t('On this page', 'Nesta página'));
      toc.innerHTML = `<p>${t('On this page', 'Nesta página')}</p><ul>${heads.map((h) =>
        `<li class="l${h.tagName[1]}"><a href="#${h.id}">${esc(h.firstChild.textContent)}</a></li>`).join('')}</ul>`;
      layout.append(toc);
      const links = new Map([...toc.querySelectorAll('a')].map((a) => [a.hash.slice(1), a]));
      const spy = () => {
        let current = heads[0];
        for (const h of heads) if (h.getBoundingClientRect().top < 120) current = h;
        links.forEach((a) => a.classList.remove('active'));
        links.get(current.id)?.classList.add('active');
      };
      addEventListener('scroll', spy, { passive: true });
      spy();
    } else if (layout) {
      layout.classList.add('no-toc');
    }
  }

  // Code: highlighting, the file name and the copy button
  const RULES = {
    dart: [
      ['c', /\/\/[^\n]*|\/\*[\s\S]*?\*\//y],
      ['s', /r?'''[\s\S]*?'''|r?"""[\s\S]*?"""|r?'(?:\\.|[^'\\\n])*'|r?"(?:\\.|[^"\\\n])*"/y],
      ['a', /@[A-Za-z_]\w*/y],
      ['k', /\b(?:abstract|as|async|await|base|break|case|catch|class|const|continue|default|deferred|do|else|enum|export|extends|extension|external|factory|false|final|for|get|hide|if|implements|import|in|interface|is|late|library|mixin|new|null|on|operator|part|required|rethrow|return|sealed|set|show|static|super|switch|sync|this|throw|true|try|typedef|var|void|when|while|with|yield)\b/y],
      ['t', /\b[A-Z]\w*\b|\b(?:int|double|num|bool|dynamic)\b/y],
      ['n', /\b\d+(?:\.\d+)?\b/y],
    ],
    json: [
      ['p', /"(?:\\.|[^"\\])*"(?=\s*:)/y],
      ['s', /"(?:\\.|[^"\\])*"/y],
      ['k', /\b(?:true|false|null)\b/y],
      ['n', /-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b/y],
    ],
    yaml: [
      ['c', /#[^\n]*/y],
      ['p', /^[ \t-]*[\w.\-/]+(?=:)/my],
      ['s', /'[^'\n]*'|"(?:\\.|[^"\\\n])*"/y],
      ['n', /\b\d+(?:\.\d+)*\b/y],
    ],
    bash: [
      ['c', /(?:^|(?<=\s))#[^\n]*/my],
      ['s', /'[^']*'|"(?:\\.|[^"\\])*"/y],
      ['a', /(?<=\s)--?[\w-]+/y],
    ],
  };
  RULES.sh = RULES.bash;
  const highlight = (src, rules) => {
    let out = '';
    let plain = '';
    let i = 0;
    while (i < src.length) {
      let hit = null;
      for (const [cls, re] of rules) {
        re.lastIndex = i;
        const m = re.exec(src);
        if (m && m.index === i && m[0].length) { hit = [cls, m[0]]; break; }
      }
      if (hit) {
        out += esc(plain) + `<span class="tok-${hit[0]}">${esc(hit[1])}</span>`;
        plain = '';
        i += hit[1].length;
      } else {
        // Skip a whole word, so a keyword inside a longer name is not matched.
        const w = /\w+|[\s\S]/y;
        w.lastIndex = i;
        const m = w.exec(src);
        plain += m[0];
        i += m[0].length;
      }
    }
    return out + esc(plain);
  };

  document.querySelectorAll('pre > code').forEach((code) => {
    const pre = code.parentElement;
    const langName = (code.className.match(/language-(\w+)/) || [])[1];
    const text = code.textContent.replace(/^\n/, '').replace(/\s+$/, '');
    if (RULES[langName]) code.innerHTML = highlight(text, RULES[langName]);
    else code.textContent = text;

    const box = document.createElement('div');
    box.className = 'code';
    pre.replaceWith(box);
    if (pre.dataset.file || pre.dataset.label) {
      const file = document.createElement('div');
      file.className = 'file';
      file.innerHTML = pre.dataset.label || esc(pre.dataset.file);
      box.append(file);
    }
    const copy = document.createElement('button');
    copy.type = 'button';
    copy.className = 'copy';
    copy.textContent = t('Copy', 'Copiar');
    copy.addEventListener('click', async () => {
      await navigator.clipboard.writeText(text);
      copy.textContent = t('Copied', 'Copiado');
      setTimeout(() => (copy.textContent = t('Copy', 'Copiar')), 1400);
    });
    const head = box.querySelector('.file');
    if (head) head.append(copy);
    else box.append(copy);
    box.append(pre);
  });

  // Paths: the same step done two ways (<div class="paths"> with one
  // <div class="path" data-path="quick" data-label="…"> per way). The
  // reader picks one; the choice holds on every page.
  const groupsOfPaths = [...document.querySelectorAll('.paths')];
  if (groupsOfPaths.length) {
    const key = 'varia.path';
    const show = (name) => {
      groupsOfPaths.forEach((g) => {
        const has = g.querySelector(`.path[data-path="${name}"]`);
        const pick = has ? name : g.querySelector('.path').dataset.path;
        g.querySelectorAll('.path').forEach((p) => (p.hidden = p.dataset.path !== pick));
        g.querySelectorAll('.path-tabs button').forEach((b) =>
          b.setAttribute('aria-selected', String(b.dataset.path === pick)));
      });
    };
    groupsOfPaths.forEach((g) => {
      const tabs = document.createElement('div');
      tabs.className = 'path-tabs';
      tabs.setAttribute('role', 'tablist');
      g.querySelectorAll('.path').forEach((p) => {
        const b = document.createElement('button');
        b.type = 'button';
        b.setAttribute('role', 'tab');
        b.dataset.path = p.dataset.path;
        b.textContent = p.dataset.label;
        b.addEventListener('click', () => {
          localStorage.setItem(key, p.dataset.path);
          show(p.dataset.path);
        });
        tabs.append(b);
      });
      g.prepend(tabs);
    });
    show(localStorage.getItem(key) || groupsOfPaths[0].querySelector('.path').dataset.path);
  }

  // Footer
  const footer = document.createElement('footer');
  footer.className = 'site-footer';
  footer.innerHTML = `<div class="inner">
    <span>Varia · ${t('Feature variants for Flutter: change by addition, not by replacement', 'Versões de features para Flutter: mude adicionando, não substituindo')}</span>
    <span><a href="${REPO}">GitHub</a> · <a href="https://pub.dev/packages/varia_flutter">pub.dev</a> · <a href="https://marketplace.visualstudio.com/items?itemName=arvidev.varia">VS Code</a> · MIT</span>
  </div>`;
  document.body.append(footer);
})();
