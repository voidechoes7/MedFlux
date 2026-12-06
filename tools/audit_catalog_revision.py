"""Compare two authorized local MedFlux staging exports without uploading them."""
import argparse
from collections import Counter
import csv
import hashlib
import json
from pathlib import Path
import re
from uuid import UUID


def read_catalog(folder):
    manifest = json.loads((folder / 'manifest.private.json').read_text(encoding='utf-8'))
    if manifest['format'] != 'qynx-private-content-v1':
        raise ValueError('Unsupported private manifest')
    prefix = manifest['r2Prefix']
    if not re.fullmatch(r'private/v\d+/', prefix):
        raise ValueError('Unexpected private object prefix')
    accepted = (folder / 'r2' / prefix).resolve()
    objects = {}
    content_hashes = Counter()
    with (folder / 'catalog_questions.private.csv').open(encoding='utf-8', newline='') as source:
        for row in csv.DictReader(source):
            key = str(UUID(row['id']))
            if key in objects or row['r2_object_key'] != f'{prefix}questions/{key}.json':
                raise ValueError('Duplicate question ID or unexpected object path')
            source_path = (accepted / 'questions' / (key + '.json')).resolve()
            if not source_path.is_relative_to(accepted):
                raise ValueError('Question object lies outside its staging directory')
            question = json.loads(source_path.read_text(encoding='utf-8'))
            # Relative object IDs for embedded media may change with the
            # release prefix. Keep comparable question structure and taxonomy.
            for media in question.get('media', []):
                if isinstance(media, dict):
                    for field, value in media.items():
                        if isinstance(value, str) and value.startswith(prefix):
                            media[field] = value[len(prefix):]
            question['catalogTaxonomy'] = [row['subject_id'], row['system_id']]
            canonical = json.dumps(question, sort_keys=True, ensure_ascii=False, separators=(',', ':'))
            objects[key] = hashlib.sha256(canonical.encode()).digest()
            stem_choices = [question.get('stemHtml'), question.get('choices')]
            content_hashes[json.dumps(stem_choices, sort_keys=True, ensure_ascii=False)] += 1
    if len(objects) != manifest['questions']:
        raise ValueError('Manifest count does not match the verified catalog')
    return manifest, objects, sum(n - 1 for n in content_hashes.values() if n > 1)


def compare(previous, candidate):
    old, old_items, _ = read_catalog(previous)
    new, new_items, duplicates = read_catalog(candidate)
    if UUID(old['idNamespace']) != UUID(new['idNamespace']):
        raise ValueError('ID namespace changed. Reconvert using the prior private manifest.')
    if new['version'] <= old['version']:
        raise ValueError('Candidate version must advance')
    shared = old_items.keys() & new_items.keys()
    return {'previousVersion': old['version'], 'candidateVersion': new['version'],
            'previousQuestions': len(old_items), 'candidateQuestions': len(new_items),
            'added': len(new_items.keys() - old_items.keys()),
            'removed': len(old_items.keys() - new_items.keys()),
            'changed': sum(old_items[id] != new_items[id] for id in shared),
            'candidateRepeatedStemAndChoices': duplicates}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('previous', type=Path)
    parser.add_argument('candidate', type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(compare(args.previous, args.candidate), indent=2))
    except (ValueError, KeyError, OSError) as error:
        # File paths and raw question data never belong in release logs.
        parser.exit(1, f'Catalog comparison failed ({type(error).__name__}). Check both private staging exports.\n')
