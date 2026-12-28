#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
"""Rigenera il feed dei numeri dei canali (data/lcn/) dalle fonti ufficiali.

    python3 tools/lcn/feed.py            scarica, controlla e riscrive ciò che è cambiato
    python3 tools/lcn/feed.py --check    controlla soltanto, senza scrivere
    python3 tools/lcn/feed.py --accept   dopo aver riletto a mano una fonte cambiata

Solo libreria standard, più `pdftotext` (poppler-utils) per i PDF. Se una fonte
non risponde, è cambiata o i dati non tornano, quel paese resta com'era e lo si
dice: si esce con 1. Poi `dart tools/embed_tv.dart`. Vedi data/lcn/README.md.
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
# Quanti numeri possono sparire in una volta prima di sospettare della fonte.
MAX_LOST = 0.2


class Refused(Exception):
    """I dati nuovi non convincono: restano quelli di prima."""


# ------------------------------------------------------------------ fonti

def fetch(url, cache=None):
    """Il contenuto di `url`. Con `cache`, una cartella di copie già scaricate."""
    name = re.sub(r'[^a-z0-9]+', '-', url.lower()).strip('-')[-120:]
    if cache and os.path.exists(os.path.join(cache, name)):
        with open(os.path.join(cache, name), 'rb') as f:
            return f.read()
    # Un nome generico: niente che dica chi sta scaricando.
    # Qualche sito rifiuta il primo e accetta il secondo, o il contrario.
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
    """Le tabelle di una pagina HTML: righe di celle, come testo."""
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
    """Chiave di un nome, per riconoscere lo stesso canale scritto in due modi."""
    s = unicodedata.normalize('NFKD', name.lower())
    s = ''.join(c for c in s if not unicodedata.combining(c))
    words = [w for w in re.findall(r'[a-z0-9+&]+', s) if w not in ('hd', 'sd', 'uhd')]
    return ' '.join(words)


def slug(name):
    return re.sub(r'[^a-z0-9]+', '-', key(name)).strip('-')


def lowest(table):
    """Un canale ripetuto più in alto (la copia HD o SD) tiene solo il numero più basso."""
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


# ---------------------------------------------------------------- Francia

FR_URL = ('https://www.csa.fr/Informer/PAF-le-paysage-audiovisuel-francais/Les-chaines-de-la-TNT/'
          'Les-chaines-locales-ou-regionales-de-la-TNT-en-metropole')


def french_names(text):
    """`KMT (Kanal Martinique Télévision)` sono due nomi; `(service payant)` nessuno."""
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
                # Nazionali e locali: ogni emittente locale ha un nome solo suo.
                for name in french_names(row[1] if len(row) > 1 else ''):
                    add(national, int(row[0]), name)
            else:
                for place, text in zip(head[1:], row[1:]):
                    region = regions.setdefault(slug(place), {'name': place, 'only': True, 'channels': {}})
                    for name in french_names(text):
                        add(region['channels'], int(row[0]), name)
    return {
        'country': 'FR', 'name': 'Francia',
        'platform': 'TNT, digitale terrestre: metropoli con le emittenti locali, e territori d\'oltremare',
        'prefixes': ['fr', 'fra', 'france'], 'sources': [FR_URL],
        'ids': ['gp', 'mq', 'gf', 're', 'yt', 'pm', 'bl', 'mf', 'pf', 'nc', 'wf'],
        'channels': national, 'regions': regions, 'least': 20,
    }


# ------------------------------------------------------------ Regno Unito

GB_URL = 'https://www.freeview.co.uk/corporate/platform-management/channel-listings'
GB_LOCAL = 'https://www.freeview.co.uk/local-tv-services'
GB_NATIONS = {'W': ('wales', 'Galles'), 'S': ('scotland', 'Scozia'), 'NI': ('northern-ireland', 'Irlanda del Nord'),
              'CI': ('channel-islands', 'Isole del Canale')}
# Sopra ci sono radio, servizi via internet e canali per adulti.
GB_LAST = 299


def build_gb(get):
    rows = next((t for t in tables(get(GB_URL).decode('utf-8', 'replace')) if t and t[0][:2] == ['LCN', 'Service']), None)
    if not rows:
        raise Refused('la pagina di Freeview non ha più la tabella dei canali')
    head = rows[0]
    lists = {col: {} for col in ['E', *GB_NATIONS]}
    for row in rows[1:]:
        row = row + [''] * (len(head) - len(row))
        if not row[0].isdigit() or int(row[0]) > GB_LAST:
            continue
        name = re.sub(r'\s*\([^)]*\)', '', row[1])
        for col in lists:
            if row[head.index(col)].strip():
                add(lists[col], int(row[0]), name)
    lists = {col: lowest(table) for col, table in lists.items()}
    national = lists['E']
    # Le emittenti locali, che Freeview elenca a parte: stanno sul 7 o sull'8.
    local = html.unescape(re.sub(r'<[^>]+>', '\n', get(GB_LOCAL).decode('utf-8', 'replace')))
    for number, text in re.findall(r'Local TV services on LCN (\d)\s*\n(.*?)(?=Local TV services on LCN|\Z)', local, re.S):
        for name in re.findall(r'([^\n]+?)\s*[-\u2013] serving ', text):
            add(national, int(number), name)
    regions = {}
    for col, (code, name) in GB_NATIONS.items():
        # Di una nazione si scrive solo ciò che cambia rispetto all'Inghilterra.
        diff = {n: names for n, names in lists[col].items() if [key(x) for x in names] != [key(x) for x in national.get(n, [])]}
        if diff:
            regions[code] = {'name': name, 'channels': diff}
    return {
        'country': 'GB', 'name': 'Regno Unito', 'platform': 'Freeview, digitale terrestre (Inghilterra)',
        'prefixes': ['uk', 'gb', 'en', 'united kingdom'], 'sources': [GB_URL, GB_LOCAL], 'ids': ['uk', 'im', 'je', 'gg'],
        'channels': national, 'regions': regions, 'least': 60,
    }


# ---------------------------------------------------------------- Austria

AT_URLS = ['https://www.simplitv.at/media/documents/simpli-Senderliste_Antenne_Plus.pdf',
           'https://www.simplitv.at/media/documents/simpliTV-Senderliste_simpli-free-Antenne.pdf']
AT_LANDS = {'W': 'Wien', 'NÖ': 'Niederösterreich', 'B': 'Burgenland', 'OÖ': 'Oberösterreich', 'S': 'Salzburg',
            'ST': 'Steiermark', 'K': 'Kärnten', 'T': 'Tirol', 'V': 'Vorarlberg'}
AT_NOT_TV = ('Hitradio Ö3', '4Mediathek')
AT_AREAS = {
    'In Wien, Niederösterreich und dem Nordburgenland': ('wien-niederoesterreich', 'Vienna, Bassa Austria e Burgenland nord'),
    'In Oberösterreich und Salzburg': ('oberoesterreich-salzburg', 'Alta Austria e Salisburgo'),
    'In der Steiermark und dem Südburgenland': ('steiermark', 'Stiria e Burgenland sud'),
    'In Tirol, Kärnten und Vorarlberg': ('tirol-kaernten-vorarlberg', 'Tirolo, Carinzia e Vorarlberg'),
}


def build_at(get):
    national, regions = {}, {}
    for url in AT_URLS:
        text = pdf_text(get(url))
        for number, name, kind in re.findall(r'(?m)^ *(\d{1,3}) {2,}(\S.*?) {2,}(simpliFREE|HD-Aktivierung|Antenne Plus)', text):
            # «ORF 2 HD 2», «ONE HD⁴»: l'ultima cifra è una nota a piè di pagina.
            name = re.sub(r'[\u00b9\u00b2\u00b3\u2070-\u2079]+$', '', name.strip())
            name = re.sub(r'^(ORF 2(?: HD| W)?) ?\d$', r'\1', name)
            # Le radio e i servizi via internet non sono canali; ORF 2 sul 9 e sul 49 è quello delle zone.
            if name in AT_NOT_TV or (key(name) == 'orf 2' and int(number) in (9, 49)):
                continue
            if int(number) not in national:
                add(national, int(number), name)
        area = None
        for line in text.split('\n'):
            line = line.strip()
            if line.endswith(':') and line[:-1] in AT_AREAS:
                area = regions.setdefault(AT_AREAS[line[:-1]][0], {'name': AT_AREAS[line[:-1]][1], 'channels': {}})
            elif area is not None:
                m = re.match(r'\W*ORF-(\S+) HD auf Senderplatz (\d+)', line)
                if m and m[1] in AT_LANDS:
                    for name in ('ORF 2 ' + AT_LANDS[m[1]], 'ORF 2 ' + m[1], 'ORF ' + m[1]):
                        add(area['channels'], int(m[2]), name)
                elif line.startswith('In ') and line.endswith(':'):
                    raise Refused('simpliTV ha cambiato le zone di ORF 2: «%s»' % line)
                elif line and not m:
                    area = None
    national = lowest(national)
    if len(regions) != len(AT_AREAS):
        raise Refused('nel PDF di simpliTV non trovo più le zone di ORF 2')
    return {
        'country': 'AT', 'name': 'Austria', 'platform': 'simpliTV, digitale terrestre (DVB-T2)',
        'prefixes': ['at', 'aut', 'austria', 'osterreich'], 'sources': AT_URLS,
        # simpliTV porta anche canali tedeschi e svizzeri, coi loro numeri.
        'ids': ['de', 'ch'],
        'channels': national, 'regions': regions, 'least': 15,
    }


# ------------------------------------------------------------ Italia
IT_PAGE = ('https://www.mimit.gov.it/it/comunicazioni/televisione/fornitori-di-servizi-di-media-audiovisivi-fsma/'
           'banda-700-fsma-nazionali')


def build_it(get):
    """Nazionali dall'elenco del ministero, che cambia nome a ogni aggiornamento; le aree restano quelle lette a mano."""
    page = get(IT_PAGE).decode('utf-8', 'replace')
    found = re.search(r'href="([^"]*/LCN_[^"/]*\d{6,8}[^"/]*\.pdf)"', page)
    if not found:
        raise Refused('nella pagina del ministero non c\'è più l\'elenco nazionale')
    url = urllib.parse.urljoin(IT_PAGE, found.group(1))
    national = {}
    for line in pdf_text(get(url)).splitlines():
        row = re.match(r'^(.+?)\s{3,}(.+?)\s{3,}(\d{1,3})\s*$', line.rstrip())
        # Le edizioni regionali di Rai 3 da 801 in su sono quelle delle altre regioni: la propria sta sul 3.
        if row and not row.group(2).strip().startswith('Rai 3 TGR'):
            add(national, int(row.group(3)), re.sub(r'\s*\(già.*$', '', row.group(2).strip()))
    old = read('it') or {}
    return {
        'country': 'IT', 'name': 'Italia', 'platform': old.get('platform', 'Digitale terrestre'),
        'prefixes': old.get('prefixes', ['it', 'ita', 'italia', 'italy']), 'ids': ['sm', 'va'],
        'sources': [url] + [u for u in old.get('sources', []) if 'LCN_AT' in u],
        'channels': lowest(national), 'regions': old.get('regions', {}), 'least': 60,
    }


# ------------------------------------------------------------ Stati Uniti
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


def build_us(get):
    """FCC: il canale virtuale di ogni stazione con licenza (piena potenza e classe A), stato per stato."""
    # Per stato e non per città: la FCC dà il comune della licenza, che non è il mercato (le stazioni di New York
    # hanno licenze a Newark, Secaucus, Paterson…), e i mercati veri sono dati privati. Nello stesso stato due città
    # possono usare lo stesso numero: allora il numero porta tutti i nominativi.
    regions = {}
    for line in get(US_URL).decode('utf-8', 'replace').splitlines():
        row = [x.strip() for x in line.split('|')]
        if len(row) < 20 or row[3] not in ('DTV', 'DCA') or row[12] != 'US' or row[11] not in US_STATES:
            continue
        if not row[-4].isdigit() or not re.match(r'^[KW][A-Z]{2,3}(-[A-Z]{2})?$', row[1]):
            continue
        region = regions.setdefault(row[11].lower(), {'name': US_STATES[row[11]], 'only': True, 'channels': {}})
        add(region['channels'], int(row[-4]), row[1])
        # Nelle playlist il nominativo compare spesso senza il suffisso (WABC per WABC-TV).
        add(region['channels'], int(row[-4]), row[1].split('-')[0])
    if len(regions) < 50:
        raise Refused('trovati solo %d stati' % len(regions))
    return {
        'country': 'US', 'name': 'Stati Uniti',
        'platform': 'Canali virtuali delle stazioni (numero principale, senza .1), stato per stato: non esiste una '
                    'numerazione nazionale, e i nomi sono i nominativi delle stazioni (WABC-TV)',
        'prefixes': ['us', 'usa', 'united states'], 'sources': [US_URL],
        'channels': {}, 'regions': dict(sorted(regions.items(), key=lambda r: r[1]['name'])), 'least': 0,
    }


# ------------------------------------------------------------ Hong Kong
HK_URL = 'https://www.ofca.gov.hk/filemanager/ofca/common/datagovhk/dtt_tv_frequency_en.csv'


def build_hk(get):
    """OFCA, dati aperti: ogni riga è un trasmettitore, e il servizio comincia col suo numero («81. Jade»)."""
    national = {}
    for service in re.findall(r'^"(\d{1,3})\.\s*([^"]+?)\s*"', get(HK_URL).decode('utf-8-sig', 'replace'), re.M):
        add(national, int(service[0]), service[1])
    return {
        'country': 'HK', 'name': 'Hong Kong', 'platform': 'Digitale terrestre',
        'prefixes': ['hk', 'hkg', 'hong kong'], 'sources': [HK_URL],
        'regional': 'Hong Kong ha una sola numerazione.',
        'channels': national, 'regions': {}, 'least': 8,
    }


# ------------------------------------------------------------ Ungheria
HU_URL = 'https://mindigtv.hu/csatornakiosztas.html'


def build_hu(get):
    """mindigTV: la tabella dei canali in chiaro, televisione e radio, con la loro posizione."""
    national = {}
    # La pagina non chiude le celle: si leggono una dopo l'altra, posizione e poi nome.
    cells = [html.unescape(re.sub(r'<[^>]+>', '', c.split('>', 1)[-1])).strip()
             for c in re.split(r'(?i)<td\b', get(HU_URL).decode('utf-8', 'replace'))[1:]]
    for number, name in zip(cells, cells[1:]):
        if number.isdigit() and name and not name.isdigit():
            for part in name.split('/'):
                add(national, int(number), part)
    return {
        'country': 'HU', 'name': 'Ungheria', 'platform': 'mindigTV, digitale terrestre: canali in chiaro',
        'prefixes': ['hu', 'hun', 'hungary', 'magyar'], 'sources': [HU_URL],
        'regional': 'mindigTV ha una sola numerazione per tutta l\'Ungheria.',
        'channels': national, 'regions': {}, 'least': 8,
    }


# ------------------------------------------------------------ Nuova Zelanda
NZ_URL = 'https://freeviewnz.tv/channels/'


def build_nz(get):
    """Freeview: l'elenco dice chi si riceve con l'antenna, la pagina di ogni canale il suo numero."""
    page = get(NZ_URL).decode('utf-8', 'replace')
    national = {}
    for platforms, path in re.findall(r'data-platforms="([^"]*)"[^>]*>\s*<a href="(/channels/[a-z0-9-]+/)"', page):
        if 'platform-aerial' not in platforms:
            continue
        title = re.search(r'<title>\s*(.+?) - Freeview channel (\d+)', get('https://freeviewnz.tv' + path).decode('utf-8', 'replace'))
        if title:
            add(national, int(title.group(2)), html.unescape(title.group(1)).strip())
    return {
        'country': 'NZ', 'name': 'Nuova Zelanda', 'platform': 'Freeview, digitale terrestre (antenna UHF)',
        'prefixes': ['nz', 'nzl', 'new zealand'], 'sources': [NZ_URL],
        'regional': 'Freeview usa gli stessi numeri in tutto il paese: alcuni canali locali si ricevono solo nella loro zona.',
        'channels': national, 'regions': {}, 'least': 15,
    }


# ------------------------------------------------------------ Australia
AU_URL = 'https://www.freeview.com.au/'
AU_API = 'https://fvau-api-prod.switch.tv/content/v1/channels/region/%s?limit=100&offset=0'
AU_STATES = {'act': 'ACT', 'nsw': 'New South Wales', 'nt': 'Northern Territory', 'qld': 'Queensland',
             'sa': 'South Australia', 'tas': 'Tasmania', 'vic': 'Victoria', 'wa': 'Western Australia'}


def build_au(get):
    """Freeview: i numeri cambiano da una zona all'altra; nazionali solo quelli uguali dappertutto."""
    codes = sorted(set(re.findall(r'region_[a-z]+_[a-z_]+', get(AU_URL).decode('utf-8', 'replace'))))
    areas = {}
    for code in codes:
        table = {}
        for channel in json.loads(get(AU_API % code))['data']:
            if isinstance(channel.get('lcn'), int) and channel.get('channel_name'):
                add(table, channel['lcn'], channel['channel_name'].strip())
        if table:
            areas[code] = lowest(table)
    national = {}
    for number, names in next(iter(areas.values())).items():
        if all(table.get(number) == names for table in areas.values()):
            national[number] = names
    regions = {}
    for code, table in areas.items():
        state, _, place = code[len('region_'):].partition('_')
        regions[code[len('region_'):].replace('_', '-')] = {
            'name': '%s: %s' % (AU_STATES.get(state, state.upper()), ' '.join(w.upper() if w in AU_STATES else w.capitalize() for w in place.split('_'))),
            'channels': {n: names for n, names in table.items() if n not in national},
        }
    return {
        'country': 'AU', 'name': 'Australia', 'platform': 'Freeview, digitale terrestre: i numeri cambiano da una zona all\'altra',
        'prefixes': ['au', 'aus', 'australia'], 'sources': [AU_URL],
        'channels': national, 'regions': regions, 'least': 5,
    }


BUILDERS = {'it': build_it, 'us': build_us, 'fr': build_fr, 'gb': build_gb, 'at': build_at, 'nz': build_nz, 'au': build_au, 'hk': build_hk, 'hu': build_hu}


# ---------------------------------------------------------------- scrittura

def dump(value, depth=0):
    """JSON leggibile: un numero per riga, i nomi sulla stessa riga."""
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
    """Ai nomi ufficiali aggiunge quelli con cui il canale compare nelle playlist."""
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
        raise Refused('trovati solo %d numeri: la fonte è cambiata?' % len(new['channels']))
    seen = {}
    for number, names in new['channels'].items():
        for name in names:
            if name.endswith('*'):
                continue
            first = seen.setdefault(key(name), number)
            if first != number and int(number) < 100:
                warn('%s: «%s» ha due numeri, %s e %s (vale il primo)' % (code, name, first, number))
    if not old:
        return
    lost = [n for n in old['channels'] if int(n) not in new['channels']]
    if len(lost) > MAX_LOST * len(old['channels']):
        raise Refused('spariti %d numeri su %d in una volta' % (len(lost), len(old['channels'])))
    gone = [r for r in old.get('regions', {}) if r not in new['regions']]
    if gone:
        raise Refused('sparite le regioni %s' % ', '.join(gone))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--check', action='store_true', help='controlla senza scrivere')
    parser.add_argument('--accept', action='store_true', help='le fonti lette a mano sono state riviste: ricorda come sono adesso')
    parser.add_argument('--force', action='store_true', help='scrive anche se sono spariti molti numeri')
    parser.add_argument('--cache', help='cartella con le fonti già scaricate (per riprovare senza rete)')
    parser.add_argument('countries', nargs='*', help='solo questi paesi (per esempio: fr gb)')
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
                refused.append('%s: %s. Restano i dati di prima.' % (code, e))
                continue
            except Exception as e:  # rete, PDF illeggibile, pagina diversa
                refused.append('%s: fonte non letta (%s: %s). Restano i dati di prima.' % (code, type(e).__name__, e))
                continue
            path = os.path.join(ALIASES, code + '.json')
            aliases = {}
            if os.path.exists(path):
                with open(path, encoding='utf-8') as f:
                    aliases = {key(k): v for k, v in json.load(f).items()}
            new['channels'] = named(new['channels'], aliases)
            for region in new['regions'].values():
                region['channels'] = named(region['channels'], aliases)
            if meta.get('regional'):
                new['regional'] = meta['regional']
            new['updated'] = old['updated'] if old else today
            if old != new:
                new['updated'] = today
            ordered = {k: new[k] for k in ['country', 'name', 'platform', 'updated', 'prefixes', 'ids', 'sources', 'regional', 'channels', 'regions'] if k in new}
            if old != ordered:
                notes.append('%s: aggiornato' % code)
                if not args.check:
                    with open(os.path.join(FEED, code + '.json'), 'w', encoding='utf-8') as f:
                        f.write(dump(ordered) + '\n')
        # Letta a mano: si può solo dire se la fonte è cambiata da allora.
        if True:
            for source in meta['sources']:
                if 'sha256' not in source:
                    continue
                try:
                    now = hashlib.sha256(get(source['url'])).hexdigest()
                except Exception as e:
                    refused.append('%s: %s non risponde (%s)' % (code, source['url'], type(e).__name__))
                    continue
                if now != source['sha256']:
                    if args.accept and not args.check:
                        source['sha256'], source['checked'] = now, today
                    else:
                        refused.append('%s: %s è cambiata: va riletta a mano, poi --accept' % (code, source['url']))
                elif not args.check:
                    source['checked'] = today

    if not args.check:
        countries = []
        for code, meta in sources['countries'].items():
            data = read(code)
            if not data:  # paese nuovo la cui fonte non si è letta
                continue
            with open(os.path.join(FEED, code + '.json'), 'rb') as f:
                digest = hashlib.sha256(f.read()).hexdigest()
            countries.append({'code': code, 'name': data['name'], 'updated': data['updated'], 'source': 'auto' if code in BUILDERS else 'manual', 'sha256': digest})
        new_index = {'format': 2, 'updated': max(c['updated'] for c in countries), 'countries': countries, 'unnumbered': sources['unnumbered']}
        for name, value in (('index', new_index), ('sources', sources)):
            with open(os.path.join(FEED, name + '.json'), 'w', encoding='utf-8') as f:
                f.write(dump(value) + '\n')
    for line in notes:
        print(line)
    for line in refused:
        print('ATTENZIONE ' + line)
    if not notes and not refused:
        print('✓ feed LCN: niente di nuovo')
    return 1 if refused else 0


if __name__ == '__main__':
    sys.exit(main())
