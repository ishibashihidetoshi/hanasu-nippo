import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';

/// 匿名で始めて、あとから Apple / Google と連携する。
/// 連携（link）しても Firebase のユーザーID は変わらないので、匿名のときの日報はそのまま引き継がれる。
abstract final class AuthService {
  static FirebaseAuth get _auth => FirebaseAuth.instance;

  static Future<void> startAnonymously() => _auth.signInAnonymously();

  /// Apple のサインインは iOS だけに出す（Android で使うには別の設定が多く必要なため）
  static bool get appleAvailable => Platform.isIOS;

  static AuthProvider provider(String id) => id == 'apple.com' ? (AppleAuthProvider()..addScope('email')) : GoogleAuthProvider();

  static Set<String> linkedProviders(User user) => {for (final p in user.providerData) p.providerId};

  /// 今の（匿名の）アカウントに連携する。
  /// 既に別のアカウントで使われていたら [AlreadyUsedException] を投げる。
  static Future<void> link(String providerId) async {
    try {
      await _auth.currentUser!.linkWithProvider(provider(providerId));
    } on FirebaseAuthException catch (e) {
      if (e.code == 'credential-already-in-use' || e.code == 'email-already-in-use') throw AlreadyUsedException();
      rethrow;
    }
  }

  /// 連携済みのアカウントにサインインする（入れ直し・別の端末で、以前の日報を読み込むとき）。
  /// link ではなく sign in：「はじめる」で作った匿名アカウントは日報が0件なので、そのまま置いていく。
  /// そのアカウントが初めて使われた（以前の日報がなかった）ときは true を返す。
  static Future<bool> signIn(String providerId) async {
    final c = await _auth.signInWithProvider(provider(providerId));
    return c.additionalUserInfo?.isNewUser ?? false;
  }

  /// ログインのアカウント自体を消す。しばらくログインしていないと、もう一度本人確認を求められる。
  static Future<void> deleteAccount() async {
    final user = _auth.currentUser!;
    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code != 'requires-recent-login') rethrow;
      await user.reauthenticateWithProvider(provider(linkedProviders(user).first));
      await user.delete();
    }
  }
}

class AlreadyUsedException implements Exception {}
