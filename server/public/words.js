// Puts the pages in the visitor's language. The words themselves are made by tools/make_web.py from the app's own.
const $ = (id) => document.getElementById(id);
const store = {
  get: (k) => { try { return localStorage.getItem(k); } catch { return null; } },
  set: (k, v) => { try { v === null ? localStorage.removeItem(k) : localStorage.setItem(k, v); } catch { /* private window */ } },
};
let words = {};
let languages = {};
let language = 'en';

// The word for a key, with names such as {email} filled in.
const T = (key, fill = {}) => String(words[key] ?? '').replace(/\{(\w+)\}/g, (all, name) => fill[name] ?? all);
// The language's name as a browser writes it.
const tag = () => ({ zh: 'zh-Hans', zh_Hant: 'zh-Hant' })[language] ?? language;
const dateWords = (time) => new Date(time).toLocaleDateString(tag(), { dateStyle: 'long' });
const priceWords = (cents) => (cents / 100).toLocaleString(tag(), { style: 'currency', currency: 'USD' });

// The visitor's own choice first, then the browser's languages in order.
function pickLanguage() {
  for (const wanted of [store.get('language'), ...(navigator.languages ?? [navigator.language])]) {
    if (!wanted) continue;
    if (Object.hasOwn(languages, wanted)) return wanted;
    const code = /^zh\b.*(hant|tw|hk|mo)/i.test(wanted) ? 'zh_Hant' : wanted.slice(0, 2).toLowerCase();
    if (Object.hasOwn(languages, code) && !/^[a-z]{3}/i.test(wanted)) return code;
  }
  return 'en';
}

const read = async (name) => (await fetch(`/words/${name}.json`)).json();

function fillPage() {
  document.documentElement.lang = tag();
  document.documentElement.dir = language === 'ar' ? 'rtl' : 'ltr';
  for (const e of document.querySelectorAll('[data-t]')) e.textContent = T(e.dataset.t);
  for (const box of document.querySelectorAll('[data-t-help]')) {
    const [title, ...lines] = words[box.dataset.tHelp];
    const head = document.createElement('h2');
    head.textContent = title;
    box.replaceChildren(head, ...lines.map((line) => {
      const p = document.createElement('p');
      // The addresses of the key pages become links.
      line.split(/((?:[a-z0-9-]+\.)+(?:com|ai)(?:\/[\w/-]+)?)/).forEach((part, i) => {
        if (i % 2 === 0) { p.append(part); return; }
        const a = document.createElement('a');
        a.href = `https://${part}`;
        a.rel = 'noreferrer';
        a.dir = 'ltr';
        a.textContent = part;
        p.append(a);
      });
      return p;
    }));
  }
}

async function useLanguage(code) {
  words = await read(code);
  language = code;
  fillPage();
}

// Ready once the words are there. The picker stays on every page.
const ready = (async () => {
  languages = await read('languages');
  await useLanguage(pickLanguage());
  const picker = $('language');
  picker.append(...Object.entries(languages).map(([code, name]) => new Option(name, code)));
  picker.value = language;
  picker.addEventListener('change', async () => {
    store.set('language', picker.value);
    await useLanguage(picker.value);
    document.dispatchEvent(new Event('language'));
  });
})();
