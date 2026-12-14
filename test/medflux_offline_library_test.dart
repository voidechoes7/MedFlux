import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:qynx_qbank/src/data/related_reading.dart';
import 'package:qynx_qbank/src/presentation/block_difficulty.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/offline_study_library.dart';
import 'package:qynx_qbank/src/presentation/offline_library_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('personal difficulty is scoped, removable and independent of scoring', () async {
    final first = BlockDifficulty('a', 'one');
    await first.load();
    await first.rate(0, 2);
    await first.rate(1, 5);
    await first.rate(2, 4);
    await first.rate(3, 6);
    final restored = BlockDifficulty('a', 'one');
    await restored.load();
    expect(restored.difficult([0, 1, 2, 3]), [1, 2]);
    expect(restored.at(3), isNull);
    for (final other in [BlockDifficulty('b', 'one'), BlockDifficulty('a', 'two')]) {
      await other.load();
      expect(other.at(1), isNull);
      other.dispose();
    }
    await restored.rate(1, null);
    await first.load();
    expect(first.at(1), isNull);
    expect(first.at(2), 4);
    first.dispose();
    restored.dispose();
  });

  test('local reading prioritizes objectives, ignores markup and supports aliases', () async {
    final guides = await StudyArticle.bundled();
    expect(caseTerms.keys.every((key) => guides.any((g) => g.id == 's1-$key')), isTrue);
    final entry = ReferenceEntry.fromJson({
      'id': 'sample', 't': 'Cystic fibrosis', 'l': 'en', 'u': 'https://example.org',
      's': ['Genetics'], 'p': 0, 'c': 'conditions', 'a': ['Mucoviscidosis'],
    });
    final found = matchReading('<p>CFTR</p>', '<div>Glycolysis and mucoviscidosis</div>',
        guides, [entry]);
    expect(found.guides.first.id, 's1-cf');
    expect(found.references.single.title, 'Cystic fibrosis');
    final empty = matchReading('', '<span title="CFTR">preCFTRextra</span>', guides, [entry]);
    expect(empty.guides, isEmpty);
    expect(empty.references, isEmpty);
  });

  test(
    'offline guides are bundled, searchable and use stable section IDs',
    () async {
      final guides = await StudyArticle.bundled();
      final cases = guides.where((a) => a.id.startsWith('s1-'));
      expect(cases.length, greaterThanOrEqualTo(48));
      for (final item in cases) {
        expect(item.exams, ['step1']);
        expect(item.sections[2].title, 'Active recall');
        expect(item.sections[3].title, 'Reasoning');
        expect(Uri.parse(item.source!).scheme, 'https');
      }
      expect(cases.where((a) => a.matches('ornithine orotate')), hasLength(1));
      expect(cases.where((a) => a.matches('outflow neural crest')), hasLength(1));
      expect(cases.where((a) => a.matches('hypocalciuria gitelman')), hasLength(1));
      expect(guides.map((a) => a.id).toSet(), hasLength(guides.length));
      expect(
        guides.where((a) => a.matches('nephron collecting')),
        hasLength(1),
      );
      expect(
        guides.every((a) => a.sections.length >= 3 && !a.personal),
        isTrue,
      );
    },
  );

  test(
    'personal documents and reading marks are scoped to a local account',
    () async {
      final user = OfflineLibraryStore('account-one');
      final other = OfflineLibraryStore('account-two');
      final guest = OfflineLibraryStore(null);
      final article = StudyArticle.fromText(
        'Renal.md',
        '# Volume\r\nFluid notes\n## Follow-up\nMore',
        'step1',
      );
      await user.saveArticles([article]);
      await user.saveProgress({
        article.id: LibraryProgress(
          section: 1,
          saved: true,
          marks: {0: 'Fluid notes'},
        ),
      });
      final restored = (await user.personalArticles()).single;
      expect(restored.id, article.id);
      expect(restored.sections.map((s) => s.title), ['Volume', 'Follow-up']);
      expect((await user.progress())[article.id]?.marks, {0: 'Fluid notes'});
      expect(await other.personalArticles(), isEmpty);
      expect(await other.progress(), isEmpty);
      expect(await guest.personalArticles(), isEmpty);
      await expectLater(guest.saveArticles([article]), throwsStateError);
    },
  );

  testWidgets(
    'guest can read, save, resume and use accessible reader controls',
    (tester) async {
      tester.view.physicalSize = const Size(900, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await StudyArticle.bundled();
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: OfflineLibraryPage())),
        );
      });
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'step 1 roadmap');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Step 1 roadmap'));
      await tester.pumpAndSettle();
      expect(find.text('Build a mechanism map'), findsOneWidget);
      await tester.tap(find.byTooltip('Save article'));
      await tester.tap(find.text('High contrast'));
      await tester.ensureVisible(find.text('Next section'));
      await tester.tap(find.text('Next section'));
      await tester.pumpAndSettle();
      expect(find.text('Move from systems to mixed blocks'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Step 1 roadmap'));
      await tester.pumpAndSettle();
      expect(find.text('Move from systems to mixed blocks'), findsOneWidget);
      expect(find.byTooltip('Remove saved article'), findsOneWidget);
    },
  );
}
