// Website consent gate. No links are released until the two documents and
// legal notice have loaded and the visitor has affirmed the current version.
// Direct app-store/public file URLs cannot themselves be made private by JS.
(() => {
  const agree = $('downloadAgree'), choices = $('downloadChoices'), status = $('downloadStatus');
  let loaded = false, generation = 0, buttons = [];
  const available = () => loaded && agree.checked;
  const refresh = () => { for (const b of buttons) b.disabled = !available(); };
  const reset = () => {
    generation++;
    loaded = false;
    agree.checked = false;
    agree.disabled = true;
    refresh();
    return generation;
  };
  const safeTarget = (item) => {
    if (!item || typeof item.platform !== 'string' || !item.platform.trim() || typeof item.url !== 'string') return null;
    try {
      const url = new URL(item.url, location.origin);
      if (url.protocol !== 'https:' || url.username || url.password) return null;
      return { platform: item.platform, url: url.href };
    } catch { return null; }
  };
  async function load() {
    const attempt = reset(), selected = language;
    choices.replaceChildren(); buttons = [];
    $('downloadAcknowledgement').textContent = '';
    $('legalUpdated').textContent = '';
    $('post').replaceChildren();
    status.textContent = '';
    const boxes = [...document.querySelectorAll('[data-legal]')];
    for (const box of boxes) box.replaceChildren();
    try {
      const [legal, targets] = await Promise.all([
        read(`legal_${selected}`),
        fetch('/download-targets.json', { cache: 'no-store' }).then(r => { if (!r.ok) throw Error('targets'); return r.json(); }),
      ]);
      if (attempt !== generation || selected !== language) return;
      if (typeof legal.version !== 'string' || !legal.version || typeof legal.updated !== 'string' || typeof legal.updatedLabel !== 'string' ||
          typeof legal.acknowledgement !== 'string' || !legal.acknowledgement.trim() || !Array.isArray(legal.address) || !legal.address.length ||
          !Array.isArray(targets) || !Array.isArray(legal.terms) || !legal.terms.length || !Array.isArray(legal.privacy) || !legal.privacy.length) throw Error('legal');
      for (const box of boxes) {
        const sections = legal[box.dataset.legal];
        box.replaceChildren(...sections.flatMap(([title, ...lines]) => {
          const h = document.createElement('h3'); h.textContent = title;
          return [h, ...lines.map(line => { const p = document.createElement('p'); p.textContent = line; return p; })];
        }));
      }
      $('post').replaceChildren(...legal.address.flatMap((line, i) => i ? [document.createElement('br'), line] : [line]));
      $('legalUpdated').textContent = `${legal.updatedLabel}: ${legal.updated}`;
      $('downloadAcknowledgement').textContent = legal.acknowledgement;
      for (const item of targets.map(safeTarget).filter(Boolean)) {
        const b = document.createElement('button');
        b.type = 'button'; b.className = 'main'; b.disabled = true;
        b.textContent = `${T('download')} — ${item.platform}`;
        b.addEventListener('click', () => {
          if (!available() || attempt !== generation || selected !== language) return;
          location.assign(item.url);
        });
        buttons.push(b); choices.append(b);
      }
      if (!buttons.length) status.textContent = legal.unavailable;
      loaded = true; agree.disabled = false; refresh();
    } catch {
      if (attempt !== generation) return;
      reset(); status.textContent = T('errOffline');
    }
  }
  agree.addEventListener('change', refresh);
  // A switch of language or a browser back/forward restore cannot reuse consent.
  $('language').addEventListener('change', reset);
  document.addEventListener('language', load);
  addEventListener('pageshow', event => { if (event.persisted) load(); });
  ready.then(load).catch(() => { reset(); status.textContent = T('errOffline'); });
})();
