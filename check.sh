#!/usr/bin/env bash
# Check that each source in data/<spice>.tsv loads and mentions the spice, by its English name
# or any local name in data/<spice>-names.tsv. Word endings count (tárkony finds tárkonyos), but
# a name must start a word (so methi does not match "something"). Reads PDFs if pdftotext exists.
#   ./check.sh fenugreek > check.tsv    rows: status (ok/NO-MENTION/DEAD), http code, iso3, dish, source
#   ./check.sh --test                   self-check of the matching rules
# NO-MENTION can be a false alarm: pages built by JavaScript, bot blocks.
set -euo pipefail
cd "$(dirname "$0")"
exec python3 -I - "$(echo "$*" | tr 'A-Z ' 'a-z-')" <<'PY'
import collections, html, os, re, shutil, subprocess, sys, unicodedata
from concurrent.futures import ProcessPoolExecutor
from multiprocessing import get_context

ALPHA = 'A-Za-zÀ-ɏͰ-Ͽἀ-῿Ѐ-ӿ԰-֏Ⴀ-ჿ'    # Latin, Greek, Cyrillic, Armenian, Georgian
UNSPACED = '฀-໿ក-៿က-႟぀-ヿ㐀-鿿가-힯'  # Thai, Lao, Khmer, Burmese, CJK: no word breaks to go by

def pattern(terms):
    alts = []
    for t in {unicodedata.normalize('NFC', t.strip()) for t in terms} - {''}:
        p = re.escape(t)
        if re.match(f'[{ALPHA}]', t):  # very short names (gad, meti) must be the whole word
            p = f'(?<![{ALPHA}]){p}' + (f'(?![{ALPHA}])' if len(t) <= 4 else '')
        elif len(t) <= 3 and not re.match(f'[{UNSPACED}]', t):
            p = rf'(?<!\w){p}(?!\w)'
        # Otherwise match anywhere: Arabic and Hebrew join "the", "and", "with" onto the word.
        alts.append(p)
    return re.compile('|'.join(alts), re.I)

def split_names(s):  # 'كمون (kammūn), كركم kurkum, zyur (Kashmiri)': romanised spellings count, language labels (capitalised) don't
    s = re.sub(r'\([A-Z][^)]*\)', '', s)
    s = re.sub(r"([^\x00-\u024f\u1e00-\u1eff]) (?=['ʿʻ]?[A-Za-zÀ-ɏḀ-ỿ])", r'\1,', s)
    return [n.strip() for n in re.split('[,()]', s) if n.strip()]

GAP = r'(?:\s|<[^>]*>)+'  # garlic cloves are not the spice; "garlic, cloves, cinnamon" is left alone
GARLIC = re.compile(rf'garlic{GAP}cloves?|garlic[\s,(:–-]*\d[^a-z,]*(?:(?:large|medium|small|fat|big){GAP})?cloves?|cloves?{GAP}(?:of{GAP})?(?:\w+{GAP})?garlic', re.I)

def text(body):
    if body.startswith(b'%PDF'):
        if not shutil.which('pdftotext'): return ''
        body = subprocess.run(['pdftotext', '-', '-'], input=body, capture_output=True).stdout
    m = re.search(rb'charset=["\']?([\w-]+)', body[:4096])
    try: s = body.decode(m[1].decode() if m else 'utf-8', 'replace')
    except LookupError: s = body.decode('utf-8', 'replace')
    s = re.sub(r'\\u([0-9a-fA-F]{4})', lambda m: chr(int(m[1], 16)), html.unescape(s))
    return unicodedata.normalize('NFC', GARLIC.sub(' ', s))

def check(row):
    iso, dish, url = row
    for _ in range(2):  # retry once: one-off failures are common
        out = subprocess.run(['curl', '-sL', '--compressed', '-m', '20', '-A', 'Mozilla', '-w', r'\n%{http_code}', '--', url],
                             capture_output=True).stdout
        body, _, code = out.rpartition(b'\n')
        code = code.decode()
        if '200' <= code < '400': break
    status = 'DEAD' if not '200' <= code < '400' else 'ok' if names.search(text(body)) else 'NO-MENTION'
    return '\t'.join((status, code, iso, dish, url))

slug = sys.argv[1]
if slug == '--test':
    def hit(term, page): return bool(pattern([term]).search(text(page.encode())))
    assert hit('tárkony', 'Tárkonyos leves') and hit('estragón', 's estrag&oacute;nom')
    assert hit('椒蒿', '凉拌椒蒿') and hit('حلبة', 'والحلبة') and hit('estragón', r'"estrag\u00f3n"')
    assert not hit('methi', 'something') and not hit('meti', 'meticulous') and hit('meti', 'a meti leaf')
    for g in '2 cloves garlic', '3 cloves of fresh garlic', '4 garlic cloves', 'garlic (2 large cloves)', '2 cloves <a href="x">garlic</a>': assert not hit('cloves', g), g
    assert hit('cloves', 'garlic, cloves, cinnamon') and hit('cloves', '6 whole cloves, 2 cloves garlic')
    assert split_names('كمون (kammūn), كركم kurkum, zyur (Kashmiri), nghệ vàng') == ['كمون', 'kammūn', 'كركم', 'kurkum', 'zyur', 'nghệ vàng']
    print('ok'); sys.exit()
if not os.path.exists(f'data/{slug}.tsv'): sys.exit(f'No data/{slug}.tsv')

def rows(f): return [l.split('\t') for l in open(f, encoding='utf-8').read().splitlines()[1:] if l]
terms = [slug.replace('-', ' ')]
if os.path.exists(f'data/{slug}-names.tsv'):
    terms += [n for _, ns in rows(f'data/{slug}-names.tsv') for n in split_names(ns)]
else:
    print(f"No data/{slug}-names.tsv; matching on '{terms[0]}' only.", file=sys.stderr)
names = pattern(terms)

# Processes, not threads: matching is slow enough to need several cores. fork, as this script comes from stdin.
with ProcessPoolExecutor(16, get_context('fork')) as pool: out = sorted(pool.map(check, rows(f'data/{slug}.tsv')))
print('\n'.join(out))
for s, n in sorted(collections.Counter(o.split('\t')[0] for o in out).items()): print(f'{n:7} {s}', file=sys.stderr)
PY
