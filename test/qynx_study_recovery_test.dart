import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:qynx_qbank/src/presentation/study_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Api implements QynxApi {
  @override DateTime? get accessExpiresAt=>null;

  final positions = <int>[];
  String? note;
  @override
  Future<Map<String, dynamic>> block(String id) async => {
    'id': id, 'mode': 'tutor', 'size': 10, 'status': 'active',
    'currentPosition': 6, 'attempts': <dynamic>[],
  };
  @override
  Future<Map<String, dynamic>> question(String id, int position) async {
    positions.add(position);
    return {'sourceId': 42, 'stemHtml': '<p>A clinical question without a topic hint.</p>',
      'choices': [{'id': 1, 'html': '<p>First option</p>'},
        {'id': 2, 'html': '<p>Second option</p>'}]};
  }
  @override
  Future<Map<String, dynamic>> savePosition(String id, int position) async =>
    throw const QynxApiException('This item was not found in your available blocks.');
  @override
  Future<Map<String, dynamic>> saveNote(String id, int position, String value) async {
    note = value;
    return {'note': value};
  }
  @override
  Future<Map<String,dynamic>> saveClock(String id,int position,int elapsed,bool paused) => savePosition(id,position);
  @override
  void clearStudyMemory() {}
  @override
  Future<void> warmBlock(String id) async {}
  @override
  Future<void> preloadImages(String id,int position) async {}
  @override
  Future<void> renewStudyLease() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('resume uses server cursor and a sync 404 never hides the question',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
      final appearance = QynxAppearance(SharedPreferencesAsync());
      final api = _Api();
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => QynxAppearanceScope(
          appearance: appearance, child: child!),
        home: StudyPage(blockId: 'test-block', api: api)));
      await tester.pumpAndSettle();
      expect(api.positions, [6]);
      expect(find.text('Question 7 / 10'), findsOneWidget);
      expect(find.textContaining('A clinical question without'), findsOneWidget);
      expect(find.text('Save progress now'), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.text('This item was not found in your available blocks.'), findsNothing);
      await tester.tap(find.byTooltip('Write note'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'A private study note');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(api.note, 'A private study note');
      await tester.tap(find.byTooltip('Save and leave'));
      await tester.pumpAndSettle();
      expect(find.text('Cloud save unconfirmed'), findsOneWidget);
      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(find.text('Save progress now'), findsOneWidget);
      expect(find.text('Resume session'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
}

