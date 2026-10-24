import unittest
from audit_qynx_media import ImageSources
from media_links import rewrite_media_links
from media_roles import roles

class ExhibitsTest(unittest.TestCase):
    def test_linked_stem_is_visible_but_explanation_gallery_is_not(self):
        stem='<p>See the <a href="media/U61985.png">exhibit</a>.</p>'
        ids={'u61985.png':'clinical-id','other.png':'feedback-id'}
        parser=ImageSources();parser.feed(stem)
        self.assertEqual(parser.sources,['media/U61985.png'])
        self.assertIn('href="qynx-media:clinical-id"',rewrite_media_links(stem,ids))
        metadata=roles('', 'U61985.png,other.png',stem,[],ids)
        self.assertEqual(metadata['explanationMediaIds'],['feedback-id'])

    def test_external_references_and_already_rewritten_links_are_unchanged(self):
        html='<a href="https://example.invalid/article.png">Reference</a><a href="qynx-media:abc">exhibit</a>'
        self.assertEqual(rewrite_media_links(html,{}),html)
        parser=ImageSources();parser.feed(html)
        self.assertEqual(parser.sources,[])

    def test_missing_linked_media_fails_before_an_import_is_published(self):
        with self.assertRaisesRegex(ValueError,'missing'):
            rewrite_media_links('<a href="media/missing.jpg">exhibit</a>',{})

if __name__=='__main__': unittest.main()
