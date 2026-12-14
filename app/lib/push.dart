import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';

/// オンにできなかった理由。理由ごとに画面のメッセージとログを分ける
enum PushResult {
  ok(''),
  denied('通知が許可されていません。設定アプリの「話すだけ日報」から通知をオンにしてください'),
  noToken('この端末を通知の宛先として登録できませんでした。電波のよい場所で、もう一度お試しください'),
  serverError('通知の宛先をサーバーに登録できませんでした。時間をおいて、もう一度お試しください');

  const PushResult(this.message);
  final String message;
}

/// 「日報ができたら通知」。通知はサーバー（AWS）から Firebase Cloud Messaging で届く。
/// ここでは許可を求め、この端末の宛先（Firebase Installation ID）をサーバーに登録・解除するだけ。
abstract final class PushNotice {
  static FirebaseMessaging get _m => FirebaseMessaging.instance;

  static void _log(String s) => debugPrint('[push] $s');

  static Future<PushResult> enable(ApiClient api) async {
    final s = await _m.requestPermission();
    _log('許可の状態: ${s.authorizationStatus.name}');
    if (s.authorizationStatus != AuthorizationStatus.authorized && s.authorizationStatus != AuthorizationStatus.provisional) {
      return PushResult.denied;
    }
    final token = await _token();
    if (token == null) return PushResult.noToken;
    try {
      await api.setPush(token, enabled: true);
    } catch (e) {
      _log('サーバーへの登録に失敗: $e');
      return PushResult.serverError;
    }
    _log('登録できました');
    return PushResult.ok;
  }

  static Future<void> disable(ApiClient api) async {
    final token = await _token();
    if (token != null) await api.setPush(token, enabled: false);
  }

  /// 端末の宛先（FID）。register() のあと onRegistered で届く。届かなければ null（理由はログに出す）
  static Future<String?> _token() async {
    final first = _m.onRegistered.first;
    try {
      await _m.register();
      return await first.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      _log('宛先（FID）が10秒で届きませんでした');
    } catch (e) {
      _log('Firebase への登録に失敗: $e');
    }
    // iOS では Apple の宛先（APNs トークン）が届いているかも出す
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final apns = await _m.getAPNSToken().catchError((_) => null);
      _log('APNs トークン: ${apns == null ? 'なし' : 'あり'}');
    }
    return null;
  }

  /// 宛先が変わったとき（入れ直しなど）に新しい宛先が届く
  static Stream<String> get tokenRefresh => _m.onRegistered;
}
