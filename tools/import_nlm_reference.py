"""Bundle the public-domain MedlinePlus summaries and their approved metadata."""

import argparse
from collections import Counter
from datetime import datetime
import gzip
from hashlib import sha256
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import unicodedata
from urllib.parse import urlsplit
from xml.etree import ElementTree as XML
from zipfile import ZipFile


SYSTEMS = {
    'Cardiovascular and blood': ('7',),
    'Brain and nerves': ('14',),
    'Mental health and behavior': ('5', '8'),
    'Respiratory': ('15',),
    'Digestive system and nutrition': ('2', '26'),
    'Kidneys and urinary system': ('11',),
    'Bones, joints and muscles': ('10', '19'),
    'Infections': ('12',),
    'Immunology': ('22',),
    'Pregnancy and reproductive health': ('4', '20', '24', '34', '42', '43'),
    'Endocrine and metabolism': ('23', '40', '45'),
    'Oncology': ('1',),
    'Genetics': ('21',),
    'Skin, hair and nails': ('18',),
    'Eyes, ears and oral health': ('9', '16', '17'),
    'Pediatrics': ('3',),
    'Tests, procedures and treatment': ('25', '35', '36', '37', '38'),
    'Prevention and public health': ('6', '27', '29', '30', '32', '33', '39', '41', '44'),
    'Toxicology and environmental health': ('28',),
    'Signs and symptoms': ('31',),
}
GROUP_SYSTEM = {group: name for name, groups in SYSTEMS.items() for group in groups}
ALLOWED_SUMMARIES = {
    'health-condition-summary': ('conditions', 'Description'),
    'gene-summary': ('genes', 'Function'),
    'chromosome-summary': ('genes', 'Description'),
    'mtdna-summary': ('genes', 'Description'),
}


def normalize(text):
    return ' '.join(text.split())


class PlainSections(HTMLParser):
    """Keep the source headings, paragraphs and lists. Drop markup and links."""

    headings = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'}
    blocks = {'p', 'li', 'br', 'div', 'dd', 'dt', 'tr', 'section', 'blockquote'}
    hidden = {'script', 'style', 'svg', 'figure', 'video', 'audio', 'iframe'}

    def __init__(self, title):
        super().__init__(convert_charrefs=True)
        self.title = title
        self.sections = []
        self.paragraphs = []
        self.fragments = []
        self.in_heading = False
        self.suppress_until = None
        self.bullet = False

    def paragraph(self):
        data = normalize(''.join(self.fragments))
        if data:
            self.paragraphs.append(('• ' if self.bullet else '') + data)
        self.fragments.clear()
        self.bullet = False

    def section(self):
        self.paragraph()
        if self.paragraphs:
            self.sections.append([self.title, '\n\n'.join(self.paragraphs)])
            self.paragraphs.clear()

    def handle_starttag(self, tag, attrs):
        tag = tag.rsplit(':', 1)[-1]
        if self.suppress_until:
            return
        if tag in self.hidden:
            self.suppress_until = tag
        elif tag in self.headings:
            self.section()
            self.in_heading = True
        elif tag in self.blocks and not self.in_heading:
            self.paragraph()
            self.bullet = tag == 'li'

    def handle_endtag(self, tag):
        tag = tag.rsplit(':', 1)[-1]
        if self.suppress_until:
            if tag == self.suppress_until:
                self.suppress_until = None
            return
        if tag in self.headings and self.in_heading:
            self.title = normalize(''.join(self.fragments)) or self.title
            self.fragments.clear()
            self.in_heading = False
        elif tag in self.blocks and not self.in_heading:
            self.paragraph()

    def handle_data(self, text):
        if not self.suppress_until:
            self.fragments.append(text)


def sections(html, label):
    parser = PlainSections(label)
    parser.feed(html)
    parser.close()
    parser.section()
    return parser.sections


def xml_tree(raw):
    if b'<!ENTITY' in raw.upper():
        raise ValueError('Unexpected XML entity declaration')
    return XML.fromstring(raw)


def source_url(url):
    parsed = urlsplit(url)
    if parsed.scheme != 'https' or parsed.netloc != 'medlineplus.gov' or parsed.query or parsed.fragment:
        raise ValueError('Unexpected MedlinePlus source URL')
    return url


def key(text):
    return ''.join(c for c in unicodedata.normalize('NFKD', text.casefold()) if not unicodedata.combining(c))


def aliases(values):
    return sorted({normalize(a) for a in values if a and 1 < len(normalize(a)) <= 150}, key=lambda a: (key(a), a))


def clinical_topics(path):
    with ZipFile(path) as archive:
        infos = archive.infolist()
        if len(infos) != 1 or infos[0].file_size > 40_000_000 or not infos[0].filename.endswith('.xml'):
            raise ValueError('Unexpected MedlinePlus topics ZIP')
        root = xml_tree(archive.read(infos[0]))
    if root.tag != 'health-topics':
        raise ValueError('Incorrect health topics document')
    articles = []
    for item in root.findall('health-topic'):
        lang = {'English': 'en', 'Spanish': 'es'}[item.attrib['language']]
        body = sections(item.findtext('full-summary', ''), 'Resumen' if lang == 'es' else 'Overview')
        groups = {GROUP_SYSTEM[g.attrib['id']] for g in item.findall('group')}
        terms = [e.text for field in ('also-called', 'see-reference') for e in item.findall(field)]
        peer = item.find('language-mapped-topic')
        articles.append(({
            'id': f"nlm-topic-{item.attrib['id']}", 't': item.attrib['title'], 'l': lang,
            'c': 'topics', 's': sorted(groups), 'a': aliases(terms),
            'u': source_url(item.attrib['url']),
            **({'x': 'nlm-topic-' + peer.attrib['id']} if peer is not None else {}),
        }, body))
    if len(articles) != int(root.attrib['total']):
        raise ValueError('Health topics count mismatch')
    date = datetime.strptime(root.attrib['date-generated'], '%m/%d/%Y %H:%M:%S').date()
    return articles, date.isoformat()


def genetics_summaries(path):
    root = xml_tree(path.read_bytes())
    articles = []
    for item in root:
        kind = item.tag.rsplit('}', 1)[-1]
        collection, label = ALLOWED_SUMMARIES[kind]
        name = item.findtext('{*}name', '').strip()
        if kind == 'gene-summary':
            title = f"{item.findtext('{*}gene-symbol')} — {name}"
        elif kind == 'chromosome-summary':
            title = 'Chromosome ' + name
        else:
            title = name
        body = []
        for html in item.findall('./{*}text-list/{*}text/{*}html'):
            body.extend(sections(XML.tostring(html, encoding='unicode'), label))
        terms = [e.text for e in item.findall('./{*}synonym-list/{*}synonym')]
        articles.append(({
            'id': f"nlm-genetics-{item.attrib['id']}", 't': title, 'l': 'en',
            'c': collection, 's': ['Genetics'], 'a': aliases(terms),
            'u': source_url(item.findtext('{*}ghr-page', '')),
        }, body))
    return articles


def export(topics, genetics, output):
    summaries, date = clinical_topics(topics)
    rows = summaries + genetics_summaries(genetics)
    rows.sort(key=lambda row: (key(row[0]['t']), row[0]['id']))
    index, chunks = [], [{} for _ in range(16)]
    seen = set()
    readable = {row['id'] for row, body in rows if body}
    for row, body in rows:
        id = row['id']
        if not body:
            continue
        if id in seen or not row['t'] or not row['s']:
            raise ValueError(f'Invalid or duplicate NLM entry {id}')
        if row.get('x', id) not in readable:
            del row['x']
        seen.add(id)
        shard = sha256(id.encode()).digest()[0] % len(chunks)
        index.append({**row, 'p': shard})
        chunks[shard][id] = body
    output.mkdir(parents=True, exist_ok=True)
    for name, item in [('index.bin', {'date': date, 'entries': index}), *[
        (f'part-{number:02d}.bin', shard) for number, shard in enumerate(chunks)
    ]]:
        raw = json.dumps(item, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
        (output / name).write_bytes(gzip.compress(raw, compresslevel=9, mtime=0))
    print(json.dumps({'topicsEdition': date, 'entries': len(index), 'languages': Counter(r['l'] for r in index),
                      'collections': Counter(r['c'] for r in index), 'shards': len(chunks),
                      'emptySourceEntriesSkipped': len(rows) - len(index)}, indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('topics', 'genetics', 'output'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    export(args.topics, args.genetics, args.output)
