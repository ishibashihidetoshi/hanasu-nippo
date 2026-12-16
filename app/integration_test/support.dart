// 撮影用（README の画像とデモ動画）。AWS・Claude・Firebase は呼ばず、架空のデータを返す偽物に差し替える。
// 本番のアプリには入らない（integration_test/ は配布するアプリに含まれない）。
import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasu_nippo/api.dart';
import 'package:hanasu_nippo/main.dart';
import 'package:hanasu_nippo/models.dart';
import 'package:hanasu_nippo/providers.dart';
import 'package:hanasu_nippo/screens/home_screen.dart' show isoDate;
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime.now();
String _day(int ago) => isoDate(_now.subtract(Duration(days: ago)));
String _at(int ago, String hhmm) => '${_day(ago)}T$hhmm:00+09:00';

/// 録音して日報にすると、この日報ができる（架空）。[count] を変えると、AI が件数を聞き間違えた日報になる
Report aiReport({int count = 3}) => Report(
      date: _day(0),
      title: '雨の日のキャンセル対策を決めた日',
      done: const ['施術 3名', 'キャンセル1件の振り替えを調整'],
      amountYen: 21000,
      count: count,
      nextPlans: [NextPlan(when: '${_day(-1)} 10:00', content: '新規の方の初回')],
      insights: const ['雨の日は前日に予約の確認を入れる'],
      corrections: const [Correction('手術', '施術')],
    );

/// 「続けて話す」で付け足したあとの日報（架空）：言い忘れた予定と気づきが増える
Report appendedReport() {
  final r = aiReport();
  return Report(
    date: r.date,
    title: r.title,
    done: [...r.done, '傘立てを入口に出した'],
    amountYen: r.amountYen,
    count: r.count,
    nextPlans: [...r.nextPlans, NextPlan(when: '${_day(-2)} 14:00', content: '雨の日のキャンセルの連絡文を作る')],
    insights: [...r.insights, '傘立てがあると、雨の日も入りやすい'],
    corrections: r.corrections,
  );
}

Report _r(int ago, String title, int? yen, int? count, String done) => Report(
      date: _day(ago),
      title: title,
      done: [done],
      amountYen: yen,
      count: count,
      nextPlans: const [],
      insights: const [],
    );

/// 一覧に並ぶ過去の日報（架空）
final pastReports = [
  SavedReport(id: 'p1', createdAt: _at(1, '19:05'), status: JobStatus.completed, report: _r(1, '常連さんの紹介が2件あった日', 26000, 4, '施術 4名')),
  SavedReport(id: 'p2', createdAt: _at(3, '18:40'), status: JobStatus.completed, report: _r(3, '新しいメニューの説明を始めた日', 18500, 2, '施術 2名')),
  SavedReport(id: 'p3', createdAt: _at(5, '18:20'), status: JobStatus.completed, report: _r(5, '備品をまとめて発注した日', 12000, 2, '備品の発注')),
  SavedReport(id: 'p4', createdAt: _at(7, '17:50'), status: JobStatus.completed, report: _r(7, '定休日前の片付けと振り返り', null, null, '店内の片付け')),
];

const _jobId = 'hanasu-0a1b2c3d-1234-4321-abcd-202612150001';

class FakeApi extends ApiClient {
  FakeApi({this.aiCount = 3}) : super(() async => 'fake-token');
  final int aiCount;

  final _saved = <SavedReport>[];
  var _polls = 0;
  var _appended = false;

  SavedReport _today([Report? r]) => SavedReport(
      id: _jobId,
      createdAt: _at(0, '18:30'),
      status: JobStatus.completed,
      report: r ?? (_appended ? appendedReport() : aiReport(count: aiCount)),
      seconds: _appended ? 42 : 30,
      transcript: _appended
          ? '今日は手術を3名。売上は2万1千円でした。…\nあと、傘立てを入口に出しました。明後日の2時に、雨の日の連絡文を作ります。'
          : '今日は手術を3名。売上は2万1千円でした。…');

  @override
  Future<String> uploadAudio(file) async => 'audio/demo/voice.m4a';
  @override
  Future<String> startTranscription(String audioKey) async => _jobId;
  @override
  Future<void> appendAudio(String reportId, String audioKey, int seconds) async {
    _appended = true;
    _polls = 0;
  }

  @override
  Future<SavedReport> getTranscription(String reportId) async => _polls++ == 0
      ? SavedReport(id: _jobId, createdAt: _at(0, '18:30'), status: JobStatus.organizing)
      : _today();
  @override
  Future<List<SavedReport>> listReports() async => [..._saved, ...pastReports];
  @override
  Future<Usage> getUsage() async => Usage(used: _saved.length, limit: 10);
  @override
  Future<void> updateReport(String reportId, Report report) async => _saved
    ..removeWhere((s) => s.id == reportId)
    ..insert(0, _today(report));
}

/// ログイン中のユーザー（匿名・架空）
class FakeUser implements User {
  @override
  String get uid => 'demo-user';
  @override
  bool get isAnonymous => true;
  @override
  List<UserInfo> get providerData => const [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// マイクを使わず、話しているような波形だけを出す録音機
class FakeRecorder implements AudioRecorder {
  final _rand = Random(7);
  @override
  Future<bool> hasPermission({bool request = true}) async => true;
  @override
  Future<void> start(RecordConfig config, {required String path}) async {}
  @override
  Stream<Amplitude> onAmplitudeChanged(Duration interval) =>
      Stream.periodic(interval, (i) => Amplitude(current: -52 + 48 * _rand.nextDouble() * (i % 9 < 7 ? 1 : 0.3), max: 0));
  @override
  Future<String?> stop() async => '/nonexistent/demo.m4a'; // 処理中の画面が消そうとするが、無くても困らない
  @override
  Future<void> cancel() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// 偽物を差し込んだアプリを起動する。[signedIn] なら「はじめる」とガイドを飛ばす
Future<void> launchApp(WidgetTester tester, {bool signedIn = false, int aiCount = 3}) async {
  setupFirebaseCoreMocks(); // Firebase には接続しない
  await Firebase.initializeApp();
  SharedPreferences.setMockInitialValues({'notifyDone': true, 'guide_done': signedIn}); // 端末の設定には書かない
  final prefs = await SharedPreferences.getInstance();
  final auth = StreamController<User?>()..add(signedIn ? FakeUser() : null);
  final api = FakeApi(aiCount: aiCount);
  await tester.pumpWidget(ProviderScope(overrides: [
    prefsProvider.overrideWithValue(prefs),
    authProvider.overrideWith((ref) => auth.stream),
    apiProvider.overrideWithValue(api),
    startAnonymouslyProvider.overrideWithValue(() async => auth.add(FakeUser())),
    recorderProvider.overrideWithValue(FakeRecorder.new),
  ], child: const App()));
  // ホームのマイクの波紋は止まらないので、落ち着くのを待たずに時間で待つ
  signedIn ? await wait(tester, 1500) : await tester.pumpAndSettle();
}

/// 見ている人が追えるように、実際の時間で待つ
Future<void> wait(WidgetTester tester, int ms) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 16));
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
}
