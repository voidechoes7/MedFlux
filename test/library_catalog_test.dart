import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/domain/library_catalog.dart';

void main() {
  test('catalog slots are unique and preserve the original Step 1 IDs', () {
    final ids = <String>{};
    final slots = <int>{};
    for (final pathway in LibraryCatalog.pathways) {
      expect(ids.add(pathway.id), isTrue);
      final sourceIds = <String>{};
      for (final source in LibraryCatalog.sourcesFor(pathway.id)) {
        expect(sourceIds.add(source.id), isTrue);
        for (final content in LibraryCatalog.packagesFor(pathway.id, source.id)) {
          expect(ids.add(content.id), isTrue);
          expect(slots.add(content.slot), isTrue);
        }
      }
    }
    expect(LibraryCatalog.forSlot(0)?.contentKind, 'step1');
    expect([for (var i = 1; i <= 3; i++) LibraryCatalog.forSlot(i)?.contentKind],
        ['assessment-1', 'assessment-2', 'assessment-3']);
    expect(slots.length, 26);
    expect(LibraryCatalog.forSlot(24)?.title, 'Form 34');
  });
}
