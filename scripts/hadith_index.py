#!/usr/bin/env python3
"""Builds app/assets/hadith/index.json from the hadith-api dataset.

The index holds only what the book list needs offline: each collection's
chapters (number, name, first and last hadith number, count) and, for each
edition the app can download, its file name, size in bytes, SHA-256 and
translator. The app checks the SHA-256 after every download, so a book on the
phone is byte-for-byte the dataset's file at the pinned commit.

It also copies the 40 Hadith of an-Nawawi (Arabic and English) into the
assets folder exactly as downloaded, so the library works offline from the
first open.

Nothing here edits hadith text: files are downloaded, hashed and copied.

Usage (downloads about 100 MB into the cache folder on the first run):
    python3 -I scripts/hadith_index.py --cache /some/empty/dir --out app/assets/hadith
"""

import argparse
import hashlib
import json
import math
import os
import shutil
import urllib.request

COMMIT = 'df57907be35291c91ad6a6691180e22ca9920784'
RAW = f'https://raw.githubusercontent.com/fawazahmed0/hadith-api/{COMMIT}'

# The collections the app shows, in order, with the usual English titles.
BOOKS = [
    ('bukhari', 'Sahih al-Bukhari'),
    ('muslim', 'Sahih Muslim'),
    ('abudawud', 'Sunan Abu Dawud'),
    ('tirmidhi', "Jami' at-Tirmidhi"),
    ('nasai', "Sunan an-Nasa'i"),
    ('ibnmajah', 'Sunan Ibn Majah'),
    ('malik', 'Muwatta Malik'),
    ('nawawi', '40 Hadith of an-Nawawi'),
]
# Arabic with harakat, then the translations the app offers.
LANGS = ['ara', 'eng', 'urd']
BUNDLED = ['ara-nawawi', 'eng-nawawi']


def fetch(cache, path):
    local = os.path.join(cache, path.replace('/', '__'))
    if not os.path.exists(local):
        with urllib.request.urlopen(f'{RAW}/{path}', timeout=300) as r, open(local + '.part', 'wb') as f:
            shutil.copyfileobj(r, f)
        os.replace(local + '.part', local)
    return local


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', required=True)
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    os.makedirs(a.cache, exist_ok=True)
    editions = json.load(open(fetch(a.cache, 'editions.json'), encoding='utf-8'))
    books = []
    for book_id, title in BOOKS:
        eds = {}
        for lang in LANGS:
            name = f'{lang}-{book_id}'
            meta = next((c for c in editions[book_id]['collection'] if c['name'] == name), None)
            if meta is None:
                continue
            path = fetch(a.cache, f'editions/{name}.min.json')
            raw = open(path, 'rb').read()
            data = json.loads(raw)
            if not any(h['text'].strip() for h in data['hadiths']):
                continue  # an empty edition (urd-nawawi)
            author = meta.get('author') or ''
            eds[lang] = {
                'file': name,
                'bytes': len(raw),
                'sha256': hashlib.sha256(raw).hexdigest(),
                'translator': None if author in ('', 'Unknown') else author,
            }
            if name in BUNDLED:
                shutil.copyfile(path, os.path.join(a.out, f'{name}.min.json'))
        ara = json.load(open(fetch(a.cache, f'editions/ara-{book_id}.min.json'), encoding='utf-8'))
        numbers = [h['hadithnumber'] for h in ara['hadiths']]
        details = ara['metadata']['section_details']
        names = ara['metadata']['sections']
        # The English edition names the chapters in English.
        eng = json.load(open(fetch(a.cache, f'editions/eng-{book_id}.min.json'), encoding='utf-8'))
        names = eng['metadata']['sections'] or names
        chapters = []
        for key in sorted(details, key=int):
            d = details[key]
            first, last = d['hadithnumber_first'], d['hadithnumber_last']
            inside = {math.floor(n) for n in numbers if first <= n <= last}
            if not inside or (key == '0' and not names.get(key)):
                continue
            chapters.append([int(key), names.get(key) or f'Book {key}', first, last, len(inside)])
        books.append({
            'id': book_id,
            'title': title,
            'count': len({math.floor(n) for n in numbers}),
            'editions': eds,
            'chapters': chapters,
        })
    index = {
        'dataset': 'fawazahmed0/hadith-api',
        'commit': COMMIT,
        'licence': 'Unlicense (public domain dedication)',
        'books': books,
    }
    with open(os.path.join(a.out, 'index.json'), 'w', encoding='utf-8') as f:
        json.dump(index, f, ensure_ascii=False, separators=(',', ':'))
        f.write('\n')
    for b in books:
        size = sum(e['bytes'] for e in b['editions'].values())
        print(f"{b['id']:10} {b['count']:5} hadith {len(b['chapters']):3} chapters {size / 1e6:6.1f} MB {list(b['editions'])}")


if __name__ == '__main__':
    main()
