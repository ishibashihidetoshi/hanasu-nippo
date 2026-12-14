import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'models.dart';

/// ログイン中のユーザー（未ログインなら null）。匿名ログインも含む。
final authProvider = StreamProvider<User?>((ref) => FirebaseAuth.instance.userChanges());

final apiProvider = Provider<ApiClient>(
  (ref) => ApiClient(() async => (await FirebaseAuth.instance.currentUser!.getIdToken())!),
);

/// 自分の日報（処理中・失敗も含む）。保存や削除のあとは ref.invalidate して取り直す。
final reportsProvider = FutureProvider.autoDispose<List<SavedReport>>((ref) => ref.watch(apiProvider).listReports());

/// main() で読み込んで差し込む（テストでは偽の値を差し込む）
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError());

class AppSettings {
  const AppSettings({required this.recordSeconds, required this.notify, required this.notifyTime});
  final int recordSeconds; // 録音の長さ（最大）
  final bool notify; // 毎日のお知らせ
  final TimeOfDay notifyTime;
}

class SettingsController extends Notifier<AppSettings> {
  SharedPreferences get _p => ref.read(prefsProvider);

  @override
  AppSettings build() => AppSettings(
        recordSeconds: _p.getInt('recordSeconds') ?? 60,
        notify: _p.getBool('notify') ?? false,
        notifyTime: TimeOfDay(hour: _p.getInt('notifyHour') ?? 18, minute: _p.getInt('notifyMinute') ?? 0),
      );

  Future<void> setRecordSeconds(int s) async {
    await _p.setInt('recordSeconds', s);
    state = build();
  }

  Future<void> setNotify(bool on, TimeOfDay time) async {
    await _p.setBool('notify', on);
    await _p.setInt('notifyHour', time.hour);
    await _p.setInt('notifyMinute', time.minute);
    state = build();
  }
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(SettingsController.new);
