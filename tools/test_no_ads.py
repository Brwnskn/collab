"""Checks that nothing a user can read speaks of ads, in all 33 languages. Run it from the repository's main folder.
Carl took the ads out on Dec 31, 2026, because there is no ad company yet. When there is one, this check goes and the words come back."""
import json, pathlib, re, unittest

# The word in each language. "annonc" and the like are only looked for where they can't mean something else.
WORDS = {
    'ar': 'إعلان', 'bg': 'реклам', 'bn': 'বিজ্ঞাপন', 'cs': 'reklam', 'da': r'annonce|reklame', 'de': r'Werbung|Anzeige[n.,]', 'el': 'διαφημ', 'en': r'\bads?\b|advert',
    'es': r'anuncio|publicidad', 'et': 'reklaam', 'fi': 'mainok|mainos', 'fr': 'publicit', 'ga': 'fógraí', 'hi': 'विज्ञापन', 'hr': 'oglas', 'hu': 'hirdetés', 'it': r'annunci|pubblicità',
    'ja': '広告', 'lt': 'reklam', 'lv': 'reklām', 'mt': 'reklam', 'nl': r'advertentie|reclame', 'pl': 'reklam', 'pt': r'anúncio|publicidade', 'ro': 'reclam[eă]', 'ru': 'реклам',
    'sk': 'reklám|reklam', 'sl': 'oglas', 'sv': r'annons|reklam', 'tr': 'reklam', 'uk': 'реклам', 'zh': '广告', 'zh_Hant': '廣告',
}
# Kept for the day there is an ad company. Nothing in the app or on the website shows them.
KEPT = {'ad', 'adReported', 'removeAds', 'reportAd', 'rowAds', 'sampleAd'}


class NoAds(unittest.TestCase):
    def test_no_word_a_user_reads_speaks_of_ads(self):
        found, read = [], 0
        for code, word in WORDS.items():
            app = json.loads(pathlib.Path(f'app/lib/l10n/app_{code}.arb').read_text())
            lines = [(k, v) for k, v in app.items() if isinstance(v, str) and not k.startswith('@') and k not in KEPT]
            for place in (f'tools/help/{code}.txt', f'tools/help/tips.{code}.txt', f'tools/terms/{code}.txt'):
                lines += [(f'{place} {n}', line) for n, line in enumerate(pathlib.Path(place).read_text().splitlines(), 1)]
            for place in (f'server/public/words/{code}.json', f'server/public/words/legal_{code}.json'):
                lines.append((place, pathlib.Path(place).read_text()))
            read += len(lines)
            found += [(code, place, line[:120]) for place, line in lines if re.search(word, line, re.I)]
        self.assertEqual(len(WORDS), 33)
        self.assertGreater(read, 33 * 1000)
        self.assertEqual(found, [])

    def test_the_kept_words_are_shown_nowhere(self):
        files = [f for f in [*pathlib.Path('app/lib').glob('*.dart'), *pathlib.Path('server/public').glob('*.*')] if f.suffix in ('.dart', '.html', '.js')]
        used = [(k, f.name) for f in files for k in KEPT if re.search(rf"\bt\.{k}\b|data-t=\"{k}\"|T\('{k}'", f.read_text())]
        self.assertEqual(used, [])

    def test_it_finds_the_word_when_it_is_there(self):
        before = json.loads(pathlib.Path('app/lib/l10n/app_en.arb').read_text())
        self.assertTrue(all(re.search(WORDS[c], json.loads(pathlib.Path(f'app/lib/l10n/app_{c}.arb').read_text())['rowAds'], re.I) for c in WORDS))
        self.assertIn('rowAds', before)


if __name__ == '__main__':
    unittest.main()
