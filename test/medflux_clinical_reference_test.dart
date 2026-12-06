import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/clinical_reference.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the bundled index supports clinical, genetic and bilingual browsing',
    () async {
      final reference = ClinicalReference();
      final index = await reference.loadIndex();
      expect(index.entries.length, greaterThan(4800));
      expect(index.byId.length, index.entries.length);
      expect(index.search(language: 'es').length, greaterThan(1000));
      expect(
        index.search(collection: ReferenceCollection.conditions).length,
        greaterThan(1200),
      );
      expect(
        index.search(collection: ReferenceCollection.genes).length,
        greaterThan(1500),
      );
      expect(
        index.entries.any(
          (entry) =>
              entry.translation != null &&
              index.byId[entry.translation]?.language != entry.language,
        ),
        isTrue,
      );
      expect(
        index.entries
            .where((entry) => entry.translation != null)
            .every((entry) => index.byId.containsKey(entry.translation)),
        isTrue,
      );

      final en = index
          .search(
            query: 'glycohemoglobin',
            language: 'en',
            system: 'Endocrine and metabolism',
            collection: ReferenceCollection.topics,
          )
          .single;
      expect(en.title, 'A1C');
      final es = index.byId[en.translation]!;
      expect(es.language, 'es');
      expect(
        index.search(query: 'hemoglobina glicosilada', language: 'es'),
        contains(es),
      );
      expect(index.search(language: 'en', initial: 'A'), contains(en));

      final article = await reference.article(en);
      final translated = await reference.article(es);
      expect(article.sections, isNotEmpty);
      expect(translated.sections, isNotEmpty);
      expect(article.sourceCredit, ClinicalReference.attribution);
      expect(Uri.parse(article.source!).host, 'medlineplus.gov');
    },
  );
}
