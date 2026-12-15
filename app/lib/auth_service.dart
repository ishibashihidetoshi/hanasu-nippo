import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// 匿名で始めて、あとから Apple / Google と連携する。
/// 連携（link）しても Firebase のユーザーID は変わらないので、匿名のときの日報はそのまま引き継がれる。
abstract final class AuthService {
  static FirebaseAuth get _auth => FirebaseAuth.instance;

  static Future<void> startAnonymously() => _auth.signInAnonymously();

  /// Apple のサインインは iOS だけに出す（Android で使うには別の設定が多く必要なため）
  static bool get appleAvailable => Platform.isIOS;

  static AuthProvider provider(String id) => id == 'apple.com' ? (AppleAuthProvider()..addScope('email')) : GoogleAuthProvider();

  /// Android の Google は、ブラウザ経由（linkWithProvider）だと Google に 400 で断られるので、
  /// 端末の Google ログイン（Credential Manager）で ID トークンを受け取り、それで連携する。
  /// Web クライアント ID は google-services.json の default_web_client_id を google_sign_in が自動で使う。
  static bool _nativeGoogle(String id) => id == 'google.com' && Platform.isAndroid;

  static Future<AuthCredential> _googleCredential() async {
    try {
      await (_googleInit ??= GoogleSignIn.instance.initialize());
      final a = await GoogleSignIn.instance.authenticate();
      return GoogleAuthProvider.credential(idToken: a.authentication.idToken);
    } on GoogleSignInException catch (e) {
      // キャンセルは、iOS のブラウザ経由のときと同じ扱いにする（画面側で黙って戻る）
      throw FirebaseAuthException(code: e.code == GoogleSignInExceptionCode.canceled ? 'canceled' : 'google-sign-in-failed', message: e.description);
    }
  }

  static Future<void>? _googleInit;

  static Set<String> linkedProviders(User user) => {for (final p in user.providerData) p.providerId};

  /// 今の（匿名の）アカウントに連携する。
  /// 既に別のアカウントで使われていたら [AlreadyUsedException] を投げる。
  static Future<void> link(String providerId) async {
    try {
      final user = _auth.currentUser!;
      _nativeGoogle(providerId) ? await user.linkWithCredential(await _googleCredential()) : await user.linkWithProvider(provider(providerId));
    } on FirebaseAuthException catch (e) {
      if (e.code == 'credential-already-in-use' || e.code == 'email-already-in-use') throw AlreadyUsedException();
      rethrow;
    }
  }

  /// 連携済みのアカウントにサインインする（入れ直し・別の端末で、以前の日報を読み込むとき）。
  /// link ではなく sign in：「はじめる」で作った匿名アカウントは日報が0件なので、そのまま置いていく。
  /// そのアカウントが初めて使われた（以前の日報がなかった）ときは true を返す。
  static Future<bool> signIn(String providerId) async {
    final c = _nativeGoogle(providerId)
        ? await _auth.signInWithCredential(await _googleCredential())
        : await _auth.signInWithProvider(provider(providerId));
    return c.additionalUserInfo?.isNewUser ?? false;
  }

  /// Apple と連携していれば、Apple で本人確認し直して、Apple との連携を解除する（App Store の審査で必須）。
  /// キャンセル・失敗したら [AppleRevokeException] を投げる。呼び出し側はそのとき何も消さない。
  /// ponytail: iPhone だけ。Android で Apple 連携は出していないので、Android からの解除は扱わない
  static Future<void> revokeAppleIfLinked() async {
    final user = _auth.currentUser!;
    if (!appleAvailable || !linkedProviders(user).contains('apple.com')) return;
    try {
      final c = await user.reauthenticateWithProvider(provider('apple.com'));
      final code = c.additionalUserInfo?.authorizationCode;
      if (code == null) throw AppleRevokeException(canceled: false);
      await _auth.revokeTokenWithAuthorizationCode(code);
    } on FirebaseAuthException catch (e) {
      throw AppleRevokeException(canceled: e.code.contains('cancel'));
    }
  }

  /// ログインのアカウント自体を消す。しばらくログインしていないと、もう一度本人確認を求められる。
  static Future<void> deleteAccount() async {
    final user = _auth.currentUser!;
    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code != 'requires-recent-login') rethrow;
      final id = linkedProviders(user).first;
      _nativeGoogle(id) ? await user.reauthenticateWithCredential(await _googleCredential()) : await user.reauthenticateWithProvider(provider(id));
      await user.delete();
    }
  }
}

class AlreadyUsedException implements Exception {}

class AppleRevokeException implements Exception {
  AppleRevokeException({required this.canceled});
  final bool canceled;

  String get message => canceled
      ? 'Apple の確認がキャンセルされたため、何も削除していません。'
      : 'Apple との連携を解除できなかったため、何も削除していません。時間をおいて、もう一度お試しください。';
}
