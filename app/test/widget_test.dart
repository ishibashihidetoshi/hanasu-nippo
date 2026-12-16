// API は偽物に差し替え、画面の表示と動きを確かめる。データはすべて架空。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasu_nippo/api.dart';
import 'package:hanasu_nippo/models.dart';
import 'package:hanasu_nippo/providers.dart';
import 'package:hanasu_nippo/screens/guide_screen.dart';
import 'package:hanasu_nippo/screens/home_screen.dart';
import 'package:hanasu_nippo/screens/processing_screen.dart';
import 'package:hanasu_nippo/screens/recording_screen.dart';
import 'package:hanasu_nippo/screens/report_list_screen.dart';
import 'package:hanasu_nippo/screens/report_screen.dart';
import 'package:hanasu_nippo/screens/saved_screen.dart';
import 'package:hanasu_nippo/screens/welcome_screen.dart';
import 'package:record/record.dart';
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
  @override
  Future<String> uploadAudio(file) async => throw StateError('送ってはいけない');
}

/// 録音機の偽物。何をされたかを記録する（音は録らない）
class FakeRecorder implements AudioRecorder {
  final calls = <String>[];
  @override
  Future<bool> hasPermission({bool request = true}) async => true;
  @override
  Future<void> start(RecordConfig config, {required String path}) async => calls.add('start');
  @override
  Stream<Amplitude> onAmplitudeChanged(Duration interval) => const Stream.empty();
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> resume() async => calls.add('resume');
  @override
  Future<String?> stop() async {
    calls.add('stop');
    return '/tmp/fake.m4a';
  }
  @override
  Future<void> cancel() async => calls.add('cancel');
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

late SharedPreferences prefs;
final recorder = FakeRecorder();

// 波紋は「視差効果を減らす」のときと同じく止めておく（止まらない動きがあると待ち合わせできないため）
Widget wrap(Widget child, FakeApi api) => ProviderScope(
      overrides: [apiProvider.overrideWithValue(api), prefsProvider.overrideWithValue(prefs), recorderProvider.overrideWithValue(() => recorder)],
      child: MaterialApp(
        home: child,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
      ),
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

    expect(find.text('¥21,000'), findsNWidgets(2)); // 今月の売上と、1件目の行
    expect(find.text('2日分'), findsOneWidget); // ¥0 の日も記録した日に数える
    expect(find.text('¥0'), findsOneWidget); // 0円の日は「¥0」と出す
    expect(find.text('売上の記録なし'), findsOneWidget);
    expect(find.text('今週'), findsOneWidget); // 今日の日報は「今週」の下に1日1行で並ぶ
    expect(find.text('先週'), findsNothing);
    expect(find.textContaining('売上の記録がない日が1日'), findsOneWidget);
    expect(find.text('処理中'), findsOneWidget);
  });

  testWidgets('確認・修正：聞き間違いの補正を表示し、直した内容とメモを保存して完了画面へ進む', (tester) async {
    await phone(tester);
    final api = FakeApi();
    await tester.pumpWidget(wrap(ReportScreen(saved: saved('r1', report()), isNew: true), api));

    expect(find.text('聞き間違いを1か所補正（「手術」→「施術」）'), findsOneWidget);

    // 売上を空欄にする → 0円ではなく「記録なし」として保存される
    await tester.ensureVisible(find.bySemanticsLabel('売上（件数）を直す'));
    await tester.tap(find.bySemanticsLabel('売上（件数）を直す'));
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
    expect(find.text('保存しました'), findsOneWidget);
    expect(find.text('LINE・メールで送る'), findsOneWidget);

    // 「間違えたので戻って直す」で、同じ日報の確認画面に戻る（直した内容のまま）
    await tester.tap(find.text('間違えたので戻って直す'));
    await tester.pumpAndSettle();
    expect(find.byType(ReportScreen), findsOneWidget);
    expect(find.text('売上の記録なし'), findsOneWidget);
  });

  testWidgets('確認・修正：直したあと「続けて話す」は上書きを確かめ、上限なら録音しない', (tester) async {
    await phone(tester);
    await tester.pumpWidget(wrap(ReportScreen(saved: saved('r1', report())), FakeApi()));
    await tester.tap(find.bySemanticsLabel('タイトルを直す'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '直したタイトル');
    await tester.tap(find.text('決定'));
    await tester.pump();
    await tester.tap(find.text('続けて話す（付け足す）'));
    await tester.pumpAndSettle();
    expect(find.text('直したところは作り直されます'), findsOneWidget);
    await tester.tap(find.text('やめる'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordingScreen), findsNothing);

    await tester.pumpWidget(wrap(ReportScreen(saved: saved('r2', report())), FakeApi(used: 10)));
    await tester.tap(find.text('続けて話す（付け足す）'));
    await tester.pumpAndSettle();
    expect(find.text('今日の上限に達しました。明日また話してください。'), findsOneWidget);
    expect(find.byType(RecordingScreen), findsNothing);
  });

  testWidgets('確認・修正：合わせて120秒話した日報には、もう付け足せない', (tester) async {
    await phone(tester);
    final full = SavedReport(id: 'r3', createdAt: today, status: JobStatus.completed, report: report(), seconds: 118);
    await tester.pumpWidget(wrap(ReportScreen(saved: full), FakeApi()));
    final b = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '合わせて120秒まで話しました'));
    expect(b.onPressed, isNull);
  });

  testWidgets('録音：「やめる」は1回確かめ、続ければ再開、やめれば送らずにホームへ戻る', (tester) async {
    await phone(tester);
    // 録音ファイルの置き場所（端末の一時フォルダ）を偽物にする
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => '/tmp');
    recorder.calls.clear();
    await tester.pumpWidget(wrap(
      Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const RecordingScreen())),
          child: const Text('ホーム'),
        ),
      ),
      FakeApi(),
    ));
    await tester.tap(find.text('ホーム'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('止めて日報にする'), findsOneWidget);
    expect(find.text('やめる（保存しない）'), findsOneWidget); // 2つのボタンはいつも両方見える

    await tester.tap(find.text('やめる（保存しない）'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('録音をやめますか？'), findsOneWidget);
    expect(recorder.calls.last, 'pause');
    await tester.tap(find.text('録音を続ける'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('録音をやめますか？'), findsNothing);
    expect(recorder.calls.last, 'resume');

    await tester.tap(find.text('やめる（保存しない）'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('やめてホームに戻る'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(RecordingScreen), findsNothing);
    expect(find.text('ホーム'), findsOneWidget);
    expect(recorder.calls, contains('cancel')); // 録った声は消し、送らない（FakeApi.uploadAudio は呼ばれていない）
    expect(recorder.calls, isNot(contains('stop')));
  });

  test('一覧の区切り：月曜はじまりで「今週／先週／それより前」', () {
    final wed = DateTime(2026, 12, 16); // 水曜
    expect(WeekGroup.of(DateTime(2026, 12, 14), wed), WeekGroup.thisWeek); // 月曜
    expect(WeekGroup.of(DateTime(2026, 12, 13), wed), WeekGroup.lastWeek); // 日曜
    expect(WeekGroup.of(DateTime(2026, 12, 7), wed), WeekGroup.lastWeek);
    expect(WeekGroup.of(DateTime(2026, 12, 6), wed), WeekGroup.older);
    expect(WeekGroup.of(DateTime(2027, 1, 3), DateTime(2027, 1, 4)), WeekGroup.lastWeek); // 年をまたいでも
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
    expect(find.text('画面を閉じても大丈夫です。\nできあがった日報は「日報一覧」タブに届きます。'), findsOneWidget);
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

  testWidgets('始め方ガイド：2枚目まで進み、スキップで二度と出さない印をつけ、録音画面は開かない', (tester) async {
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
    final container = ProviderScope.containerOf(tester.element(find.byType(GuideScreen)));
    container.read(openRecorderProvider.notifier).state = true; // スキップで false に戻ること
    await tester.tap(find.text('スキップ'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('guide_done'), isTrue);
    expect(container.read(openRecorderProvider), isFalse);
    expect(container.read(tabProvider), 0);
  });
}
