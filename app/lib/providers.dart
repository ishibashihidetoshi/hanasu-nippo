import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'auth_service.dart';
import 'models.dart';
import 'push.dart';

/// ログイン中のユーザー（未ログインなら null）。匿名ログインも含む。
final authProvider = StreamProvider<User?>((ref) => FirebaseAuth.instance.userChanges());

final apiProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    () async => (await FirebaseAuth.instance.currentUser!.getIdToken())!,
    appCheckToken: () => FirebaseAppCheck.instance.getToken(),
  ),
);

/// いまのユーザーID。別のアカウントに切り替えると変わり、それに紐づく情報が読み直される
final uidProvider = Provider<String?>((ref) => ref.watch(authProvider.select((u) => u.valueOrNull?.uid)));

/// 自分の日報（処理中・失敗も含む）。保存や削除のあとは ref.invalidate して取り直す。
final reportsProvider = FutureProvider.autoDispose<List<SavedReport>>((ref) {
  ref.watch(uidProvider);
  return ref.watch(apiProvider).listReports();
});

/// 今日あと何回作れるか。日報を作ったあとは ref.invalidate する
final usageProvider = FutureProvider.autoDispose<Usage>((ref) {
  ref.watch(uidProvider);
  return ref.watch(apiProvider).getUsage();
});

/// 以前のアカウントにサインインし直したあと：日報を読み直し、通知を使っていれば宛先を新しいユーザーで登録し直す
Future<void> reloadForSignedInUser(WidgetRef ref) async {
  ref.invalidate(reportsProvider);
  ref.invalidate(usageProvider);
  if (ref.read(settingsProvider).notifyDone == true) await PushNotice.enable(ref.read(apiProvider));
}

/// 匿名で始める処理と録音機。撮影用のテスト（integration_test）で偽物に差し替える
final startAnonymouslyProvider = Provider<Future<void> Function()>((ref) => AuthService.startAnonymously);
final recorderProvider = Provider<AudioRecorder Function()>((ref) => AudioRecorder.new);

/// 始め方ガイドを閉じたあと、録音画面をすぐ開くか
final openRecorderProvider = StateProvider<bool>((ref) => false);

/// 下のタブ（0: 話す、1: 日報）。処理中の画面から「一覧へ戻る」で切り替えるため
final tabProvider = StateProvider<int>((ref) => 0);

/// main() で読み込んで差し込む（テストでは偽の値を差し込む）
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError());

class AppSettings {
  const AppSettings({required this.recordSeconds, required this.notifyDone, this.guideDone = false});
  final int recordSeconds; // 録音の長さ（最大）
  final bool? notifyDone; // 日報ができたら通知。null はまだ聞いていない
  final bool guideDone; // 始め方ガイドを一度出したか
}

class SettingsController extends Notifier<AppSettings> {
  SharedPreferences get _p => ref.read(prefsProvider);

  @override
  AppSettings build() => AppSettings(
        recordSeconds: _p.getInt('recordSeconds') ?? 60, notifyDone: _p.getBool('notifyDone'),
        guideDone: _p.getBool('guide_done') ?? false,
      );

  Future<void> setRecordSeconds(int s) async {
    await _p.setInt('recordSeconds', s);
    state = build();
  }

  Future<void> setGuideDone() async {
    await _p.setBool('guide_done', true);
    state = build();
  }

  Future<void> setNotifyDone(bool on) async {
    await _p.setBool('notifyDone', on);
    state = build();
  }
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(SettingsController.new);
