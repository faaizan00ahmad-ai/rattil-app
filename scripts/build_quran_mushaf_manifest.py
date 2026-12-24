#!/usr/bin/env python3
"""Builds app/assets/quran_mushaf/manifest.json from local copies of the
downloaded files (see app/assets/quran/MUSHAF_SOURCE.md). It records each
file's size and SHA-256 and, per page, the first ayah on it. It never
changes a file: the app and scripts/upload_quran_mushaf.sh refuse any file
whose bytes differ from what is recorded here.

Usage: scripts/build_quran_mushaf_manifest.py <fonts dir> <pages dir> <translations dir> <out>
  fonts dir:        nuqayah/qpc-fonts mushaf-v2 (QCF2001.ttf ... QCF2604.ttf, QCF2BSML.ttf)
  pages dir:        zonetecde/mushaf-layout v2 mushaf/QPC2 (page-001.json ... page-604.json)
  translations dir: fawazahmed0/quran-api editions (the files named in TRANSLATIONS)
"""
import hashlib, json, os, sys

FONTS_COMMIT = '8a4f39d563ea69c994416a1692827e38156c548d'
PAGES_COMMIT = 'd826d1b6640483ae02707a050774e6b0665ffce2'
TRANS_COMMIT = '93e6f64925ae76273520d636fcaaf061129f2316'

TRANSLATIONS = [
    # id, language, name, translator, file
    ('en.pickthall', 'en', 'English', 'Mohammed Marmaduke Pickthall (1930)', 'eng-mohammedmarmadu.json'),
    ('ur.jalandhry', 'ur', 'Urdu', 'Fateh Muhammad Jalandhry', 'urd-fatehmuhammadja.json'),
    ('ur.maududi', 'ur', 'Urdu', 'Abul A\'la Maududi', 'urd-abulaalamaududi.json'),
    ('hi.farooq', 'hi', 'Hindi', 'Suhel Farooq Khan and Saifur Rahman Nadwi', 'hin-suhelfarooqkhan.json'),
]


def entry(path):
    data = open(path, 'rb').read()
    return [len(data), hashlib.sha256(data).hexdigest()]


def main(fonts, pages, trans, out):
    files = {}
    starts = []
    for p in range(1, 605):
        files[f'v2/fonts/QCF2{p:03d}.ttf'] = entry(os.path.join(fonts, f'QCF2{p:03d}.ttf'))
        page_path = os.path.join(pages, f'page-{p:03d}.json')
        files[f'v2/pages/page-{p:03d}.json'] = entry(page_path)
        d = json.load(open(page_path, encoding='utf-8'))
        first = next(w['location'] for l in d['lines'] for w in l.get('words', []))
        s, a, _ = first.split(':')
        starts.append([int(s), int(a)])
    files['v2/fonts/QCF2BSML.ttf'] = entry(os.path.join(fonts, 'QCF2BSML.ttf'))
    translations = []
    for tid, lang, name, by, f in TRANSLATIONS:
        path = os.path.join(trans, f)
        d = json.load(open(path, encoding='utf-8'))
        assert len(d['quran']) == 6236, f
        files[f'translations/{f}'] = entry(path)
        translations.append({'id': tid, 'language': lang, 'name': name, 'by': by, 'file': f'translations/{f}'})
    manifest = {
        'edition': 'KFGQPC QCF v2 (Madani mushaf, 1421H print), 604 pages, 15 lines',
        'upstream': {
            'v2/fonts/': f'https://raw.githubusercontent.com/nuqayah/qpc-fonts/{FONTS_COMMIT}/mushaf-v2/',
            'v2/pages/': f'https://raw.githubusercontent.com/zonetecde/mushaf-layout/{PAGES_COMMIT}/mushaf/QPC2/',
            'translations/': f'https://raw.githubusercontent.com/fawazahmed0/quran-api/{TRANS_COMMIT}/editions/',
        },
        'pageStarts': starts,
        'translations': translations,
        'files': files,
    }
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, 'w', encoding='utf-8') as fh:
        json.dump(manifest, fh, separators=(',', ':'), sort_keys=False)
        fh.write('\n')


if __name__ == '__main__':
    if len(sys.argv) != 5:
        print(__doc__)
        sys.exit(1)
    main(*sys.argv[1:])
