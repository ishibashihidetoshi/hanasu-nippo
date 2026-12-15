// API は偽物に差し替え、画面の表示と動きを確かめる。データはすべて架空。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasu_nippo/api.dart';
import 'package:hanasu_nippo/models.dart';
import 'package:hanasu_nippo/providers.dart';
import 'package:hanasu_nippo/screens/guide_screen.dart';
import 'package:hanasu_nippo/screens/home_screen.dart';
import 'package:hanasu_nippo/screens/processing_screen.dart';
import 'package:hanasu_nippo/screens/report_list_screen.dart';
import 'package:hanasu_nippo/screens/report_screen.dart';
import 'package:hanasu_nippo/screens/saved_screen.dart';
import 'package:hanasu_nippo/screens/welcome_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

final today = isoDate(DateTime.now());

Report report({int? amount = 21000, int? count = 3, String title = '施術3件と備品の発注'}) => Report(
      date: today,
      title: title,
      done: const ['田中様（架空）の施術', '備品の発注'],
      amountYen: amount,
      count: count,
      nextPlans: const [NextPlan(when: '2026-12-15 10:00', content: '佐藤様（架空）の予約')],
      insights: const ['タオルの在庫が少ない'],
      corrections: const [Correction('手術', '施術')],
    );

SavedReport saved(String id, Report? r, {JobStatus status = JobStatus.completed}) =>
    SavedReport(id: id, createdAt: '${today}T18:00:00+09:00', status: status, report: r, transcript: '今日は、手術を3件…');

class FakeApi extends ApiClient {
  FakeApi({this.reports = const [], this.statuses = const [], this.used = 0}) : super(() async => 'fake-token');
  final int used;
  final List<SavedReport> reports;
  final List<SavedReport> statuses; // getTranscription が順に返すもの
  final updated = <String, Report>{};
  var _i = 0;

  @override
  Future<List<SavedReport>> listReports() async => reports;
  @override
  Future<Usage> getUsage() async => Usage(used: used, limit: 10);
  @override
  Future<void> updateReport(String reportId, Report report) async => updated[reportId] = report;
  @override
  Future<SavedReport> getTranscription(String reportId) async => statuses[(_i++).clamp(0, statuses.length - 1)];
}

late SharedPreferences prefs;

Widget wrap(Widget child, FakeApi api) => ProviderScope(
      overrides: [apiProvider.overrideWithValue(api), prefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(home: child),
    );

const jobId = 'hanasu-12345678-1234-1234-1234-123456789abc';

void main() {
  // iPhone くらいの縦長の画面で確かめる
  Future<void> phone(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  testWidgets('一覧：今月の合計を出し、「¥0」と「売上の記録なし」と「処理中」を文字で分けて表示する', (tester) async {
    await phone(tester);
    await tester.pumpWidget(wrap(
      const ReportListScreen(),
      FakeApi(reports: [
        saved('a', report()),
        saved('b', report(amount: 0, count: 0, title: '休みの日')),
        saved('c', report(amount: null, count: null, title: '売上を言い忘れた日')),
        saved('d', null, status: JobStatus.organizing),
      ]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('¥21,000'), findsOneWidget); // 今月の売上
    expect(find.text('¥21,000・3件', findRichText: true), findsOneWidget); // 1件目
    expect(find.text('¥0・0件', findRichText: true), findsOneWidget); // 0円の日は「¥0」と出す
    expect(find.text('売上の記録なし'), findsOneWidget);
    expect(find.textContaining('売上の記録がない日が1日'), findsOneWidget);
    expect(find.text('処理中'), findsOneWidget);
  });

  testWidgets('確認・修正：聞き間違いの補正を表示し、直した内容とメモを保存して完了画面へ進む', (tester) async {
    await phone(tester);
    final api = FakeApi();
    await tester.pumpWidget(wrap(ReportScreen(saved: saved('r1', report()), isNew: true), api));

    expect(find.text('聞き間違いを1か所補正（「手術」→「施術」）'), findsOneWidget);

    // 売上を空欄にする → 0円ではなく「記録なし」として保存される
    await tester.ensureVisible(find.byTooltip('売上を直す'));
    await tester.tap(find.byTooltip('売上を直す'));
    await tester.pump();
    expect(find.text('決定'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '売上（円）'), '');
    await tester.tap(find.text('決定'));
    await tester.pump();
    expect(find.text('売上の記録なし'), findsOneWidget);
    expect(find.text('3件'), findsOneWidget); // 件数はそのまま

    await tester.ensureVisible(find.byType(TextField).last);
    await tester.enterText(find.byType(TextField).last, '次回は肩甲骨まわり');
    await tester.tap(find.text('この内容で保存する'));
    await tester.pumpAndSettle();

    final r = api.updated['r1']!;
    expect(r.amountYen, isNull);
    expect(r.count, 3);
    expect(r.memo, '次回は肩甲骨まわり');
    expect(r.corrections.single.corrected, '施術');
    expect(find.byType(SavedScreen), findsOneWidget);
    expect(find.text('PDFで保存'), findsOneWidget);
  });

  testWidgets('処理中：受付番号と3つの段階を文字で示し、できたら確認画面へ進む', (tester) async {
    await phone(tester);
    final api = FakeApi(statuses: [
      saved(jobId, null, status: JobStatus.inProgress),
      saved(jobId, null, status: JobStatus.organizing),
      saved(jobId, report()),
    ]);
    await tester.pumpWidget(wrap(const ProcessingScreen(reportId: jobId), api));
    await tester.pump();

    expect(find.text(receiptNoOf(jobId)), findsOneWidget); // 4桁の受付番号
    expect(receiptNoOf(jobId), hasLength(4));
    expect(find.text('画面を閉じても大丈夫です。\nできあがった日報は「日報」タブに届きます。'), findsOneWidget);
    expect(find.text('できあがるまでお待ちください'), findsOneWidget);

    await tester.pump(pollInterval);
    await tester.pump();
    expect(find.text('処理中'), findsOneWidget); // 文字にする
    await tester.pump(pollInterval);
    await tester.pump();
    expect(find.text('完了'), findsNWidgets(2)); // 送る・文字にする が完了、整理が処理中

    await tester.pump(pollInterval);
    await tester.pump();
    await tester.tap(find.text('できあがりを見る'));
    await tester.pumpAndSettle();
    expect(find.byType(ReportScreen), findsOneWidget);
  });

  testWidgets('話す：1日の上限に達したら「今日の上限に達しました」と出し、録音を始めない', (tester) async {
    await phone(tester);
    await tester.pumpWidget(wrap(const HomeScreen(), FakeApi(used: 10)));
    await tester.pumpAndSettle();
    expect(find.text('今日の上限に達しました'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('今日の上限に達しました'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget); // 録音画面へ進まない
  });

  testWidgets('はじめる：同意にチェックするまで押せない', (tester) async {
    await phone(tester);
    await tester.pumpWidget(const MaterialApp(home: WelcomeScreen()));
    FilledButton start() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'はじめる'));
    expect(start().onPressed, isNull);
    expect(find.text('登録不要'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(start().onPressed, isNotNull);
  });

  testWidgets('始め方ガイド：2枚目まで進み、スキップで二度と出さない印をつける', (tester) async {
    await phone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs), authProvider.overrideWith((ref) => Stream.value(null))],
      child: const MaterialApp(home: GuideScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('話すだけで、日報ができます。'), findsOneWidget);
    await tester.tap(find.text('次へ'));
    await tester.pumpAndSettle();
    expect(find.text('機種変更しても日報を残すには'), findsOneWidget);
    expect(find.text('連携済みのアカウントでログイン'), findsOneWidget);
    await tester.tap(find.text('スキップ'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('guide_done'), isTrue);
  });
}
