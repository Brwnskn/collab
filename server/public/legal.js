// Shows the terms and the privacy statement in the visitor's language.
const fillLegal = async () => {
  const requested = language;
  const legal = await read(`legal_${requested}`);
  if (requested !== language) return;
  $('legalUpdated').textContent = `${legal.updatedLabel}: ${legal.updated}`;
  for (const box of document.querySelectorAll('[data-legal]')) {
    box.replaceChildren(...legal[box.dataset.legal].flatMap(([title, ...lines]) => {
      const head = document.createElement('h2');
      head.textContent = title;
      return [head, ...lines.map((line) => { const p = document.createElement('p'); p.textContent = line; return p; })];
    }));
  }
  $('post').replaceChildren(...legal.address.flatMap((line, i) => (i ? [document.createElement('br'), line] : [line])));
};
document.addEventListener('language', fillLegal);
ready.then(fillLegal).then(() => { if (location.hash) document.querySelector(location.hash)?.scrollIntoView(); });
