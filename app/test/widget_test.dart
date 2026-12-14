// API は偽物に差し替え、画面の表示と「直して保存」の動きを確かめる。データはすべて架空。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasu_nippo/api.dart';
import 'package:hanasu_nippo/models.dart';
import 'package:hanasu_nippo/providers.dart';
import 'package:hanasu_nippo/screens/report_edit_screen.dart';
import 'package:hanasu_nippo/screens/report_list_screen.dart';

const report = Report(
  date: '2026-12-14',
  done: ['田中様（架空）の施術', '備品の発注'],
  amountYen: 21000,
  count: 3,
  nextPlans: [NextPlan(when: '2026-12-15 10:00', content: '佐藤様（架空）の予約')],
  insights: ['タオルの在庫が少ない'],
);

class FakeApi extends ApiClient {
  FakeApi() : super(() async => 'fake-token');
  final saved = <String, Report>{};

  @override
  Future<void> updateReport(String reportId, Report report) async => saved[reportId] = report;

  @override
  Future<List<SavedReport>> listReports() async =>
      [const SavedReport(id: 'r1', createdAt: '2026-12-14T18:00:00+09:00', report: report)];
}

Widget wrap(Widget child, FakeApi api) => ProviderScope(
      overrides: [apiProvider.overrideWithValue(api)],
      child: MaterialApp(home: child),
    );

void main() {
  testWidgets('一覧に日付・内容・売上が出る', (tester) async {
    await tester.pumpWidget(wrap(const ReportListScreen(), FakeApi()));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-14'), findsOneWidget);
    expect(find.text('¥21000'), findsOneWidget);
    expect(find.textContaining('田中様（架空）の施術'), findsOneWidget);
  });

  testWidgets('日報を直して保存すると、直した内容が API に送られる', (tester) async {
    final api = FakeApi();
    await tester.pumpWidget(wrap(const ReportEditScreen(reportId: 'r1', report: report), api));

    expect(find.text('2026-12-14 の日報'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '売上（円）'), '');
    await tester.enterText(find.widgetWithText(TextField, '気づき・課題'), 'タオルを発注した\n午後が空きがち');
    await tester.tap(find.text('保存する'));
    await tester.pumpAndSettle();

    final saved = api.saved['r1']!;
    expect(saved.amountYen, isNull); // 空欄は 0 ではなく「記録なし」
    expect(saved.count, 3);
    expect(saved.insights, ['タオルを発注した', '午後が空きがち']);
    expect(saved.nextPlans.single.when, '2026-12-15 10:00');
    expect(saved.nextPlans.single.content, '佐藤様（架空）の予約');
  });
}
