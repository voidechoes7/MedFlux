import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/offline_study_library.dart';
import 'package:qynx_qbank/src/presentation/offline_library_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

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

  testWidgets('public shell requests a private file and keeps the search usable', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: OfflineLibraryPage(accountId: 'reader'),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Open library file'), findsOneWidget);
    expect(find.textContaining('MedlinePlus'), findsNothing);
    await tester.enterText(find.byType(TextField), 'example');
    await tester.pump();
    expect(find.byTooltip('Clear search'), findsOneWidget);
    await tester.tap(find.text('My notes'));
    await tester.pumpAndSettle();
    expect(find.text('Import TXT or Markdown'), findsOneWidget);
  });
}
