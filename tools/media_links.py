"""Rewrite relative exhibit links; external reference URLs remain untouched."""
import re
from pathlib import Path
from audit_qynx_media import canonical_name, SUPPORTED

LINK = re.compile(r'(?is)(<\s*a\b[^>]*?\bhref\s*=\s*)(["\x27])(.*?)\2')

def rewrite_media_links(markup, ids):
    def replace(match):
        name = canonical_name(match[3])
        if name is None or Path(name).suffix not in SUPPORTED:
            return match[0]
        if name not in ids:
            raise ValueError('Linked exhibit is missing from the media inventory')
        return match[1] + match[2] + 'qynx-media:' + ids[name] + match[2]
    return LINK.sub(replace, markup or '')
