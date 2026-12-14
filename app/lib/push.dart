import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';

import 'api.dart';

/// 「日報ができたら通知」。通知はサーバー（AWS）から Firebase Cloud Messaging で届く。
/// ここでは許可を求め、この端末の宛先（トークン）をサーバーに登録・解除するだけ。
abstract final class PushNotice {
  static FirebaseMessaging get _m => FirebaseMessaging.instance;

  /// 許可されて登録できたら true
  static Future<bool> enable(ApiClient api) async {
    final s = await _m.requestPermission();
    if (s.authorizationStatus != AuthorizationStatus.authorized && s.authorizationStatus != AuthorizationStatus.provisional) return false;
    final token = await _token();
    if (token == null) return false;
    await api.setPush(token, enabled: true);
    return true;
  }

  static Future<void> disable(ApiClient api) async {
    final token = await _token();
    if (token != null) await api.setPush(token, enabled: false);
  }

  /// 端末の宛先（Firebase Installation ID）。register() のあと onRegistered で届く。
  /// iOS では Apple のプッシュの準備ができてから届くので、届かなければ（シミュレータなど）null
  static Future<String?> _token() async {
    final first = _m.onRegistered.first.timeout(const Duration(seconds: 10));
    await _m.register();
    try {
      return await first;
    } on TimeoutException {
      return null;
    }
  }

  /// 宛先が変わったとき（入れ直しなど）に新しい宛先が届く
  static Stream<String> get tokenRefresh => _m.onRegistered;
}
