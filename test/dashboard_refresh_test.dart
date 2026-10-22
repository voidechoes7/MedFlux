import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/data/user_database.dart';
import 'package:qynx_qbank/src/domain/content_models.dart';
import 'package:qynx_qbank/src/domain/library_catalog.dart';
import 'package:qynx_qbank/src/domain/study_models.dart';
import 'package:qynx_qbank/src/presentation/home_shell.dart';
import 'package:qynx_qbank/src/presentation/pages/create_test_page.dart';
import 'package:qynx_qbank/src/presentation/pages/settings_page.dart';
import 'package:qynx_qbank/src/presentation/pages/study_screen.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';
import 'package:qynx_qbank/src/presentation/widgets/page_frame.dart';

class _PreviewController extends AppController {
  _PreviewController(this.user, NeoPalette palette) : super.forTesting(AppState(
    status: BootstrapStatus.ready, contentReady: true, activeSlot: 4,
    questionCount: 1200, palette: palette, stats: const DashboardStats(
      totalQuestions: 1200, answered: 180, correct: 140, incorrect: 40,
      omitted: 0, marked: 12, sessions: 9)));
  final UserDatabase user;
  @override
  UserDatabase get userDatabase => user;
  @override
  List<LibraryPackage> installedPackages() => [
    for (final slot in [0, 4, 12]) LibraryCatalog.forSlot(slot)!,
  ];
  @override
  int availableQuestionCount(TestConfiguration configuration) =>
    configuration.pool == QuestionPool.marked ? 12 : 40;
  @override
  List<TaxonomyItem> subjectsForSlot(int slot) => const [
    TaxonomyItem(id: 1, label: 'Internal medicine', count: 40)];
  @override
  List<TaxonomyItem> systemsForSlot(int slot, {int? subjectId}) => const [
    TaxonomyItem(id: 7, label: 'Cardiovascular', count: 40)];
  @override
  List<PerformanceItem> systemPerformance({String? sessionId, int? slot}) => const [
    PerformanceItem(id: 7, label: 'Cardiovascular', correct: 2, incorrect: 4)];
  @override
  Question question(int id) => Question(id: id, stemHtml: '<p>Preview question for interface testing.</p>',
    explanationHtml: '<p>Preview explanation.</p>', correctAnswerId: 1,
    subjectId: 1, systemId: 7, title: 'Preview question', questionType: 0,
    questionFormatType: 0, mediaName: null, otherMediaNames: const [], parentQuestionId: null,
    answers: const [AnswerChoice(answerId: 1, html: 'Choice A', correctPercentage: null),
      AnswerChoice(answerId: 2, html: 'Choice B', correctPercentage: null)]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final candidates = [
      if (Platform.isWindows) 'C:/Windows/Fonts/segoeui.ttf',
      if (Platform.isMacOS) '/System/Library/Fonts/SFNS.ttf',
      if (Platform.isMacOS) '/System/Library/Fonts/Supplemental/Arial.ttf',
      if (Platform.isLinux) '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
      if (Platform.isLinux) '/usr/share/fonts/truetype/liberation2/LiberationSans-Regular.ttf',
    ];
    final font = candidates.map(File.new).firstWhere((file) => file.existsSync());
    final bytes = await font.readAsBytes();
    for (final family in ['Roboto', '.SF UI Text', '.SF UI Display', 'Preview Sans']) {
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
    await (FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  late Directory directory;
  late UserDatabase user;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('neo-dashboard-ui');
    user = await UserDatabase.open('${directory.path}/user.db');
    user.registerContent(packageId: 'library-4:preview', contentKind: 'library-4',
      contentVersion: 'preview', sourceSha256: 'preview', manifestSha256: 'preview',
      installedPath: directory.path, questionCount: 40, validationReport: const {});
    final id = user.createSession(configuration: const TestConfiguration(packageSlot: 4),
      questionIds: const [400000001, 400000002], contentPackageId: 'library-4:preview');
    user.submitAnswer(sessionId: id, position: 0, questionId: 400000001,
      selectedAnswerId: 1, correctAnswerId: 1, timeSpentSeconds: 45, contentVersion: 'preview');
  });
  tearDown(() async { user.close(); await directory.delete(recursive: true); });

  Future<void> pump(WidgetTester tester, NeoPalette palette,
      {Size size = const Size(390, 844), double scale = 1, Brightness brightness = Brightness.dark, Widget? page}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(overrides: [
      appControllerProvider.overrideWith((ref) => _PreviewController(user, palette)),
    ], child: MaterialApp(theme: buildNeoTheme(brightness, palette),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: RepaintBoundary(key: const ValueKey('preview'), child: child!)),
      home: page ?? const HomeShell())));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('preview')));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final file = File('build/ui-previews/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
    });
  }

  testWidgets('presets retain the active package and open editable setup', (tester) async {
    await pump(tester, NeoPalette.ocean);
    await tester.scrollUntilVisible(find.text('Quick 10').hitTestable(), 320,
      scrollable: find.descendant(of: find.byType(PageFrame),
        matching: find.byType(Scrollable)).first);
    await tester.tap(find.text('Quick 10'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final page = tester.widget<CreateTestPage>(find.byType(CreateTestPage));
    expect(page.initialConfiguration.packageSlot, 4);
    expect(page.initialConfiguration.questionCount, 10);
    expect(page.initialConfiguration.pool, QuestionPool.unused);
    expect(find.byType(StudyScreen), findsNothing); // It does not start a block prematurely.
  });
  testWidgets('resume opens the existing session without creating another', (tester) async {
    final sessionId = user.sessions().single.id;
    await pump(tester, NeoPalette.obsidian);
    await tester.scrollUntilVisible(find.text('Resume session').hitTestable(), 200,
      scrollable: find.descendant(of: find.byType(PageFrame),
        matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume session'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    expect(find.byType(StudyScreen), findsOneWidget, reason: 'Resume must open the original block after its route transition.');
    expect(tester.widget<StudyScreen>(find.byType(StudyScreen)).sessionId, sessionId);
    expect(user.sessions().length, 1);
    await tester.pumpWidget(const SizedBox()); // Stop the active study timer.
  });
  testWidgets('system back confirms before leaving an active study block', (tester) async {
    final id = user.sessions().single.id;
    await pump(tester, NeoPalette.ocean, page: Builder(builder: (context) =>
      Scaffold(body: Center(child: FilledButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => StudyScreen(sessionId: id))),
        child: const Text('Open block'))))));
    await tester.tap(find.text('Open block'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave this session?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.byType(StudyScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.byType(StudyScreen), findsNothing);
    expect(user.loadSession(id).status, 'active');
    expect(user.sessions(), hasLength(1));
    expect(tester.takeException(), isNull);
  });
  testWidgets('navigator summarizes progress and jumps to unanswered', (tester) async {
    final id = user.sessions().single.id;
    user.toggleMarked(400000002);
    await pump(tester, NeoPalette.ocean, page: Builder(builder: (context) =>
      Scaffold(body: Center(child: FilledButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => StudyScreen(sessionId: id))),
        child: const Text('Open block'))))));
    await tester.tap(find.text('Open block'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Question navigator'));
    await tester.pumpAndSettle();
    expect(find.text('1 answered · 1 unanswered'), findsOneWidget);
    expect(find.bySemanticsLabel('Question 2, unanswered, marked'), findsOneWidget);
    await tester.tap(find.text('Jump to first unanswered'));
    await tester.pumpAndSettle();
    expect(find.text('Q 2/2'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('daily goal edits persist as an encrypted-sync compatible setting', (tester) async {
    await pump(tester, NeoPalette.sakura);
    await tester.scrollUntilVisible(find.text('Edit goal').hitTestable(), 220,
      scrollable: find.descendant(of: find.byType(PageFrame),
        matching: find.byType(Scrollable)).first);
    await tester.tap(find.text('Edit goal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('40 / day'));
    await tester.tap(find.text('Save goal'));
    await tester.pumpAndSettle();
    expect(user.readSetting('daily_question_goal'), 40);
    expect(tester.takeException(), isNull);
  });
  for (final palette in [NeoPalette.obsidian, NeoPalette.parchment, NeoPalette.ocean, NeoPalette.sakura]) {
    testWidgets('${palette.name} phone dashboard preview', (tester) async {
      await pump(tester, palette);
      await capture(tester, 'dashboard-${palette.name}');
    });
  }
  testWidgets('parchment light dashboard preview', (tester) async {
    await pump(tester, NeoPalette.parchment, brightness: Brightness.light);
    await capture(tester, 'dashboard-parchment-light');
  });
  testWidgets('iPhone dock slides to the editable test setup', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
    await pump(tester, NeoPalette.sakura);
    final gesture = await tester.startGesture(tester.getCenter(find.text('Home')));
    await gesture.moveTo(tester.getCenter(find.text('Test')));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(CreateTestPage), findsOneWidget);
    await capture(tester, 'iphone-create-test');
    } finally { debugDefaultTargetPlatformOverride = null; }
  });
  testWidgets('small phone with larger text has no overflow', (tester) async {
    await pump(tester, NeoPalette.parchment, size: const Size(320, 720), scale: 1.4);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await capture(tester, 'dashboard-small-large-text');
  });
  testWidgets('desktop dashboard preview', (tester) async {
    await pump(tester, NeoPalette.ocean, size: const Size(1440, 1000));
    await capture(tester, 'dashboard-desktop');
  });
  testWidgets('theme picker uses readable miniature surfaces', (tester) async {
    await pump(tester, NeoPalette.ocean, page: const SettingsPage());
    expect(find.text('Obsidian'), findsOneWidget);
    expect(find.text('Prism glass'), findsOneWidget);
    expect(find.text('Parchment'), findsNothing);
    await capture(tester, 'theme-picker');
  });
}
