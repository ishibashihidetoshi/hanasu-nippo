// API は偽物に差し替え、画面の表示と動きを確かめる。データはすべて架空。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasu_nippo/api.dart';
import 'package:hanasu_nippo/models.dart';
import 'package:hanasu_nippo/providers.dart';
import 'package:hanasu_nippo/screens/home_screen.dart' show isoDate;
import 'package:hanasu_nippo/screens/processing_screen.dart';
import 'package:hanasu_nippo/screens/report_list_screen.dart';
import 'package:hanasu_nippo/screens/report_screen.dart';
import 'package:hanasu_nippo/screens/saved_screen.dart';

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
  FakeApi({this.reports = const [], this.statuses = const []}) : super(() async => 'fake-token');
  final List<SavedReport> reports;
  final List<SavedReport> statuses; // getTranscription が順に返すもの
  final updated = <String, Report>{};
  var _i = 0;

  @override
  Future<List<SavedReport>> listReports() async => reports;
  @override
  Future<void> updateReport(String reportId, Report report) async => updated[reportId] = report;
  @override
  Future<SavedReport> getTranscription(String reportId) async => statuses[(_i++).clamp(0, statuses.length - 1)];
}

Widget wrap(Widget child, FakeApi api) => ProviderScope(
      overrides: [apiProvider.overrideWithValue(api)],
      child: MaterialApp(home: child),
    );

void main() {
  testWidgets('一覧：今月の合計を出し、「¥0」と「売上の記録なし」と「処理中」を文字で分けて表示する', (tester) async {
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

    expect(find.text('¥21,000'), findsNWidgets(2)); // 今月の売上と、1件目
    expect(find.text('¥0'), findsOneWidget);
    expect(find.text('売上の記録なし'), findsOneWidget);
    expect(find.textContaining('売上の記録がない日が1日'), findsOneWidget);
    expect(find.text('処理中'), findsOneWidget);
  });

  testWidgets('確認・修正：聞き間違いの補正を表示し、直した内容とメモを保存して完了画面へ進む', (tester) async {
    final api = FakeApi();
    await tester.pumpWidget(wrap(ReportScreen(saved: saved('r1', report()), isNew: true), api));

    expect(find.text('聞き間違いを補正しました'), findsOneWidget);
    expect(find.text('「手術」→「施術」'), findsOneWidget);

    // 売上を空欄にする → 0円ではなく「記録なし」として保存される
    final salesRow = find.ancestor(of: find.text('売上と件数'), matching: find.byType(Row)).first;
    await tester.ensureVisible(salesRow);
    await tester.tap(find.descendant(of: salesRow, matching: find.text('直す')));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, '売上（円）'), '');
    await tester.tap(find.text('決定'));
    await tester.pump();
    expect(find.text('売上の記録なし'), findsOneWidget);
    expect(find.text('3件'), findsOneWidget); // 件数はそのまま

    await tester.enterText(find.byType(TextField).last, '次回は肩甲骨まわり');
    await tester.ensureVisible(find.text('この内容で保存する'));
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
    final api = FakeApi(statuses: [
      saved('hanasu-1', null, status: JobStatus.inProgress),
      saved('hanasu-1', null, status: JobStatus.organizing),
      saved('hanasu-1', report()),
    ]);
    await tester.pumpWidget(wrap(const ProcessingScreen(reportId: 'hanasu-1'), api));
    await tester.pump();

    expect(find.text('hanasu-1'), findsOneWidget);
    expect(find.text('画面を閉じても大丈夫です。できあがった日報は「日報」のタブに届きます。'), findsOneWidget);

    await tester.pump(pollInterval);
    await tester.pump();
    expect(find.text('進行中'), findsOneWidget); // 文字にする
    await tester.pump(pollInterval);
    await tester.pump();
    expect(find.text('完了'), findsNWidgets(2)); // 送る・文字にする が完了、整理が進行中

    await tester.pump(pollInterval);
    await tester.pumpAndSettle();
    expect(find.byType(ReportScreen), findsOneWidget);
  });
}
