#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
"""Regenerates the feed of channel numbers (data/lcn/) from the official sources.

    python3 tools/lcn/feed.py            downloads, checks and rewrites what changed
    python3 tools/lcn/feed.py --check    checks only, without writing
    python3 tools/lcn/feed.py --accept   after rereading a changed source by hand

Standard library only, plus `pdftotext` (poppler-utils) for the PDFs. If a source does not
answer, has changed or the data do not add up, that country stays as it was and it says so: it
exits with 1. Then `dart tools/embed_tv.dart`. See data/lcn/README.md.
"""
import argparse
import datetime
import hashlib
import html
import json
import os
import re
import subprocess
import sys
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FEED = os.path.join(ROOT, 'data', 'lcn')
ALIASES = os.path.join(ROOT, 'tools', 'lcn', 'aliases')
# How many numbers may disappear at once before the source becomes suspect.
MAX_LOST = 0.2


class Refused(Exception):
    """The new data are not convincing: the previous ones stay."""


# ---------------------------------------------------------------- sources

def fetch(url, cache=None):
    """The content of `url`. With `cache`, a folder of copies already downloaded."""
    name = re.sub(r'[^a-z0-9]+', '-', url.lower()).strip('-')[-120:]
    if cache and os.path.exists(os.path.join(cache, name)):
        with open(os.path.join(cache, name), 'rb') as f:
            return f.read()
    # A generic name: nothing that says who is downloading. Some sites refuse the first and accept
    # the second, or the other way round.
    for agent in ('Mozilla/5.0 (lcn-feed)', 'curl/8.5.0'):
        try:
            req = urllib.request.Request(url, headers={'User-Agent': agent, 'Accept': '*/*'})
            with urllib.request.urlopen(req, timeout=90) as res:
                data = res.read(20_000_000)
            break
        except urllib.error.HTTPError as e:
            if e.code != 403 or agent.startswith('curl'):
                raise
    if cache:
        os.makedirs(cache, exist_ok=True)
        with open(os.path.join(cache, name), 'wb') as f:
            f.write(data)
    return data


def pdf_text(data):
    done = subprocess.run(['pdftotext', '-layout', '-', '-'], input=data, capture_output=True, check=True)
    return done.stdout.decode('utf-8', 'replace')


def tables(page):
    """The tables of an HTML page: rows of cells, as text."""
    def cell(raw):
        raw = re.sub(r'(?i)<br\s*/?>|</p>|</li>|</div>', '\n', raw)
        text = html.unescape(re.sub(r'<[^>]+>', '', raw)).replace('\xa0', ' ')
        return '\n'.join(filter(None, (re.sub(r'\s+', ' ', line).strip() for line in text.split('\n'))))
    out = []
    for table in re.findall(r'(?is)<table\b.*?</table>', page):
        rows = [[cell(c) for c in re.findall(r'(?is)<t[dh]\b[^>]*>(.*?)</t[dh]>', row)]
                for row in re.findall(r'(?is)<tr\b[^>]*>(.*?)</tr>', table)]
        out.append([r for r in rows if r])
    return out


def key(name):
    """Key of a name, to recognise the same channel written in two ways."""
    s = unicodedata.normalize('NFKD', name.lower())
    s = ''.join(c for c in s if not unicodedata.combining(c))
    words = [w for w in re.findall(r'[a-z0-9+&]+', s) if w not in ('hd', 'sd', 'uhd')]
    return ' '.join(words)


def slug(name):
    return re.sub(r'[^a-z0-9]+', '-', key(name)).strip('-')


def lowest(table):
    """A channel repeated higher up (the HD or SD copy) keeps only the lowest number."""
    seen, out = set(), {}
    for number in sorted(table):
        names = [n for n in table[number] if key(n) not in seen]
        seen.update(key(n) for n in names)
        if names:
            out[number] = names
    return out


def add(table, number, name):
    name = name.strip()
    if name and 0 < number < 1000 and name not in table.setdefault(number, []):
        table[number].append(name)


# ----------------------------------------------------------------- France

FR_URL = ('https://www.csa.fr/Informer/PAF-le-paysage-audiovisuel-francais/Les-chaines-de-la-TNT/'
          'Les-chaines-locales-ou-regionales-de-la-TNT-en-metropole')


def french_names(text):
    """`KMT (Kanal Martinique Télévision)` is two names; `(service payant)` none."""
    out = []
    for line in text.split('\n'):
        inside = re.findall(r'\(([^)]*)\)', line)
        out.append(re.sub(r'\([^)]*\)', '', line))
        out += [x for x in inside if 'payant' not in x]
    return [re.sub(r'\s+', ' ', n).strip() for n in out if n.strip()]


def build_fr(get):
    all_tables = tables(get(FR_URL).decode('utf-8', 'replace'))
    national, regions = {}, {}
    for rows in all_tables:
        head = rows[0]
        if not head or not head[0].lower().startswith('numéros logiques'):
            continue
        for row in rows[1:]:
            if not row[0].isdigit():
                continue
            if len(head) == 2:
                # National and local: every local broadcaster has a name all of its own.
                for name in french_names(row[1] if len(row) > 1 else ''):
                    add(national, int(row[0]), name)
            else:
                for place, text in zip(head[1:], row[1:]):
                    region = regions.setdefault(slug(place), {'name': place, 'only': True, 'channels': {}})
                    for name in french_names(text):
                        add(region['channels'], int(row[0]), name)
    return {
        'country': 'FR', 'name': 'Francia', 'name_en': 'France',
        'platform': 'TNT, digitale terrestre: metropoli con le emittenti locali, e territori d\'oltremare',
        'platform_en': 'TNT, digital terrestrial: metropolitan France with its local stations, and the overseas territories',
        'prefixes': ['fr', 'fra', 'france'], 'sources': [FR_URL],
        'ids': ['gp', 'mq', 'gf', 're', 'yt', 'pm', 'bl', 'mf', 'pf', 'nc', 'wf'],
        'channels': national, 'regions': regions, 'least': 20,
    }


# ------------------------------------------------------------- Italy
IT_PAGE = ('https://www.mimit.gov.it/it/comunicazioni/televisione/fornitori-di-servizi-di-media-audiovisivi-fsma/'
           'banda-700-fsma-nazionali')


def build_it(get):
    """National ones from the ministry's list, which changes name at every update; the areas stay those read by hand."""
    page = get(IT_PAGE).decode('utf-8', 'replace')
    found = re.search(r'href="([^"]*/LCN_[^"/]*\d{6,8}[^"/]*\.pdf)"', page)
    if not found:
        raise Refused('the national list is no longer on the ministry page')
    url = urllib.parse.urljoin(IT_PAGE, found.group(1))
    national = {}
    for line in pdf_text(get(url)).splitlines():
        row = re.match(r'^(.+?)\s{3,}(.+?)\s{3,}(\d{1,3})\s*$', line.rstrip())
        # The regional editions of Rai 3 from 801 up are those of the other regions: one's own is on 3.
        if row and not row.group(2).strip().startswith('Rai 3 TGR'):
            add(national, int(row.group(3)), re.sub(r'\s*\(già.*$', '', row.group(2).strip()))
    old = read('it') or {}
    return {
        'country': 'IT', 'name': 'Italia', 'name_en': 'Italy',
        'platform': old.get('platform', 'Digitale terrestre'), 'platform_en': old.get('platform_en', 'Digital terrestrial'),
        'prefixes': old.get('prefixes', ['it', 'ita', 'italia', 'italy']), 'ids': ['sm', 'va'],
        'sources': [url] + [u for u in old.get('sources', []) if 'LCN_AT' in u],
        'channels': lowest(national), 'regions': old.get('regions', {}), 'least': 60,
    }


# ---------------------------------------------------------- United States
US_URL = 'https://transition.fcc.gov/fcc-bin/tvq?list=4&status=LIC'
US_STATES = {
    'AL': 'Alabama', 'AK': 'Alaska', 'AZ': 'Arizona', 'AR': 'Arkansas', 'CA': 'California', 'CO': 'Colorado',
    'CT': 'Connecticut', 'DE': 'Delaware', 'DC': 'District of Columbia', 'FL': 'Florida', 'GA': 'Georgia', 'HI': 'Hawaii',
    'ID': 'Idaho', 'IL': 'Illinois', 'IN': 'Indiana', 'IA': 'Iowa', 'KS': 'Kansas', 'KY': 'Kentucky', 'LA': 'Louisiana',
    'ME': 'Maine', 'MD': 'Maryland', 'MA': 'Massachusetts', 'MI': 'Michigan', 'MN': 'Minnesota', 'MS': 'Mississippi',
    'MO': 'Missouri', 'MT': 'Montana', 'NE': 'Nebraska', 'NV': 'Nevada', 'NH': 'New Hampshire', 'NJ': 'New Jersey',
    'NM': 'New Mexico', 'NY': 'New York', 'NC': 'North Carolina', 'ND': 'North Dakota', 'OH': 'Ohio', 'OK': 'Oklahoma',
    'OR': 'Oregon', 'PA': 'Pennsylvania', 'RI': 'Rhode Island', 'SC': 'South Carolina', 'SD': 'South Dakota',
    'TN': 'Tennessee', 'TX': 'Texas', 'UT': 'Utah', 'VT': 'Vermont', 'VA': 'Virginia', 'WA': 'Washington',
    'WV': 'West Virginia', 'WI': 'Wisconsin', 'WY': 'Wyoming', 'PR': 'Puerto Rico', 'VI': 'Isole Vergini americane',
    'GU': 'Guam', 'AS': 'Samoa americane', 'MP': 'Marianne Settentrionali',
}

US_ENGLISH = {'VI': 'U.S. Virgin Islands', 'AS': 'American Samoa', 'MP': 'Northern Mariana Islands'}


def state(code):
    """The Italian name, and the English one where it differs."""
    return {'name': US_STATES[code], **({'name_en': US_ENGLISH[code]} if code in US_ENGLISH else {})}


def build_us(get):
    """FCC: the virtual channel of every licensed station (full power and class A), state by state."""
    # By state and not by city: the FCC gives the community of licence, which is not the market (the New York
    # stations are licensed in Newark, Secaucus, Paterson…), and the real markets are private data. In the same
    # state two cities may use the same number: then the number carries all the call signs.
    regions = {}
    for line in get(US_URL).decode('utf-8', 'replace').splitlines():
        row = [x.strip() for x in line.split('|')]
        if len(row) < 20 or row[3] not in ('DTV', 'DCA') or row[12] != 'US' or row[11] not in US_STATES:
            continue
        if not row[-4].isdigit() or not re.match(r'^[KW][A-Z]{2,3}(-[A-Z]{2})?$', row[1]):
            continue
        region = regions.setdefault(row[11].lower(), dict(state(row[11]), only=True, channels={}))
        add(region['channels'], int(row[-4]), row[1])
        # In playlists the call sign often appears without the suffix (WABC for WABC-TV).
        add(region['channels'], int(row[-4]), row[1].split('-')[0])
    if len(regions) < 50:
        raise Refused('found only %d states' % len(regions))
    return {
        'country': 'US', 'name': 'Stati Uniti', 'name_en': 'United States',
        'platform': 'Canali virtuali delle stazioni (numero principale, senza .1), stato per stato: non esiste una '
                    'numerazione nazionale, e i nomi sono i nominativi delle stazioni (WABC-TV)',
        'platform_en': 'Virtual channels of the stations (main number, without .1), state by state: there is no national '
                       'numbering, and the names are the stations\' call signs (WABC-TV)',
        'prefixes': ['us', 'usa', 'united states'], 'sources': [US_URL],
        'channels': {}, 'regions': dict(sorted(regions.items(), key=lambda r: r[1]['name'])), 'least': 0,
    }


# ------------------------------------------------------------ Hong Kong
HK_URL = 'https://www.ofca.gov.hk/filemanager/ofca/common/datagovhk/dtt_tv_frequency_en.csv'


def build_hk(get):
    """OFCA, open data: each row is a transmitter, and the service begins with its number ("81. Jade")."""
    national = {}
    for service in re.findall(r'^"(\d{1,3})\.\s*([^"]+?)\s*"', get(HK_URL).decode('utf-8-sig', 'replace'), re.M):
        add(national, int(service[0]), service[1])
    return {
        'country': 'HK', 'name': 'Hong Kong', 'name_en': 'Hong Kong',
        'platform': 'Digitale terrestre', 'platform_en': 'Digital terrestrial',
        'prefixes': ['hk', 'hkg', 'hong kong'], 'sources': [HK_URL],
        'regional': 'Hong Kong ha una sola numerazione.', 'regional_en': 'Hong Kong has a single numbering.',
        'channels': national, 'regions': {}, 'least': 8,
    }


BUILDERS = {'it': build_it, 'us': build_us, 'fr': build_fr, 'hk': build_hk}


# ------------------------------------------------------------------ writing

def dump(value, depth=0):
    """Readable JSON: one number per line, the names on the same line."""
    pad = '  ' * depth
    if isinstance(value, dict):
        if not value:
            return '{}'
        inner = ',\n'.join('%s  %s: %s' % (pad, json.dumps(k, ensure_ascii=False), dump(v, depth + 1)) for k, v in value.items())
        return '{\n%s\n%s}' % (inner, pad)
    if isinstance(value, list) and any(isinstance(v, (dict, list)) for v in value):
        return '[\n%s\n%s]' % (',\n'.join(pad + '  ' + dump(v, depth + 1) for v in value), pad)
    return json.dumps(value, ensure_ascii=False)


def read(name):
    path = os.path.join(FEED, name + '.json')
    if not os.path.exists(path):
        return None
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def named(numbers, aliases):
    """Adds to the official names those under which the channel appears in playlists."""
    out = {}
    for number in sorted(numbers):
        names = []
        for official in numbers[number]:
            for name in aliases.get(key(official), [official]) + [official]:
                if name.lower() not in [x.lower() for x in names]:
                    names.append(name)
        out[str(number)] = names
    return out


def check(code, new, old, warn):
    if len(new['channels']) < new.pop('least'):
        raise Refused('found only %d numbers: has the source changed?' % len(new['channels']))
    seen = {}
    for number, names in new['channels'].items():
        for name in names:
            if name.endswith('*'):
                continue
            first = seen.setdefault(key(name), number)
            if first != number and int(number) < 100:
                warn('%s: «%s» has two numbers, %s and %s (the first applies)' % (code, name, first, number))
    if not old:
        return
    lost = [n for n in old['channels'] if int(n) not in new['channels']]
    if len(lost) > MAX_LOST * len(old['channels']):
        raise Refused('%d numbers out of %d gone at once' % (len(lost), len(old['channels'])))
    gone = [r for r in old.get('regions', {}) if r not in new['regions']]
    if gone:
        raise Refused('regions gone: %s' % ', '.join(gone))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--check', action='store_true', help='check without writing')
    parser.add_argument('--accept', action='store_true', help='the sources read by hand have been reviewed: remember them as they are now')
    parser.add_argument('--force', action='store_true', help='write even if many numbers are gone')
    parser.add_argument('--cache', help='folder with sources already downloaded (to retry without network)')
    parser.add_argument('countries', nargs='*', help='only these countries (for example: it fr)')
    args = parser.parse_args()
    today = datetime.date.today().isoformat()
    notes, refused = [], []
    sources = read('sources')
    index = read('index')
    known = {c['code']: c for c in index['countries']}

    def get(url):
        return fetch(url, args.cache)

    for code, meta in sources['countries'].items():
        if args.countries and code not in args.countries:
            continue
        old = read(code)
        if code in BUILDERS:
            try:
                new = BUILDERS[code](get)
                check(code, new, None if args.force else old, notes.append)
            except Refused as e:
                refused.append('%s: %s. The previous data stay.' % (code, e))
                continue
            except Exception as e:  # network, unreadable PDF, different page
                refused.append('%s: source not read (%s: %s). The previous data stay.' % (code, type(e).__name__, e))
                continue
            path = os.path.join(ALIASES, code + '.json')
            aliases = {}
            if os.path.exists(path):
                with open(path, encoding='utf-8') as f:
                    aliases = {key(k): v for k, v in json.load(f).items()}
            new['channels'] = named(new['channels'], aliases)
            for region in new['regions'].values():
                region['channels'] = named(region['channels'], aliases)
            for field in ('regional', 'regional_en'):
                if meta.get(field):
                    new[field] = meta[field]
            new['updated'] = old['updated'] if old else today
            if old != new:
                new['updated'] = today
            ordered = {k: new[k] for k in ['country', 'name', 'name_en', 'platform', 'platform_en', 'updated', 'prefixes', 'ids', 'sources', 'regional',
                                      'regional_en', 'channels', 'regions'] if k in new}
            if old != ordered:
                notes.append('%s: updated' % code)
                if not args.check:
                    with open(os.path.join(FEED, code + '.json'), 'w', encoding='utf-8') as f:
                        f.write(dump(ordered) + '\n')
        # Read by hand: all that can be said is whether the source has changed since then.
        if True:
            for source in meta['sources']:
                if 'sha256' not in source:
                    continue
                try:
                    now = hashlib.sha256(get(source['url'])).hexdigest()
                except Exception as e:
                    refused.append('%s: %s does not answer (%s)' % (code, source['url'], type(e).__name__))
                    continue
                if now != source['sha256']:
                    if args.accept and not args.check:
                        source['sha256'], source['checked'] = now, today
                    else:
                        refused.append('%s: %s has changed: read it again by hand, then --accept' % (code, source['url']))
                elif not args.check:
                    source['checked'] = today

    if not args.check:
        countries = []
        for code, meta in sources['countries'].items():
            data = read(code)
            if not data:  # new country whose source has not been read
                continue
            with open(os.path.join(FEED, code + '.json'), 'rb') as f:
                digest = hashlib.sha256(f.read()).hexdigest()
            countries.append({'code': code, 'name': data['name'], 'name_en': data['name_en'], 'updated': data['updated'], 'source': 'auto' if code in BUILDERS else 'manual', 'sha256': digest})
        new_index = {'format': 2, 'updated': max(c['updated'] for c in countries), 'countries': countries, 'unnumbered': sources['unnumbered']}
        for name, value in (('index', new_index), ('sources', sources)):
            with open(os.path.join(FEED, name + '.json'), 'w', encoding='utf-8') as f:
                f.write(dump(value) + '\n')
    for line in notes:
        print(line)
    for line in refused:
        print('WARNING ' + line)
    if not notes and not refused:
        print('✓ LCN feed: nothing new')
    return 1 if refused else 0


if __name__ == '__main__':
    sys.exit(main())
