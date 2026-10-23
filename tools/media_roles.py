"""Separate source question media from supplementary explanation galleries."""
from audit_qynx_media import ImageSources, canonical_name

def inline_names(markup):
    parser = ImageSources()
    parser.feed(markup or '')
    return {canonical_name(raw) for raw in parser.sources}

def roles(main, others, stem, choices, ids):
    visible = inline_names(stem)
    for choice in choices:
        visible |= inline_names(choice)
    primary = [canonical_name(main)] if (main or '').strip() else []
    supplementary = [canonical_name(v.strip()) for v in (others or '').split(',') if v.strip()]
    if any(name not in ids for name in primary + supplementary):
        raise ValueError('Unknown media role reference')
    visible |= set(primary)
    return {
        'mediaRoleVersion': 2,
        'attachedMediaIds': list(dict.fromkeys(ids[name] for name in primary)),
        'explanationMediaIds': list(dict.fromkeys(ids[name] for name in supplementary if name not in visible)),
    }
