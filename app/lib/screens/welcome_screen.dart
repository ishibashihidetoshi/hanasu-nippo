import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../auth_service.dart';
import '../theme.dart';
import 'terms_screen.dart';

/// 1. はじめる：ログイン画面は出さず、「はじめる」で匿名ログインする
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  var _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } on FirebaseAuthException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('はじめられませんでした：${e.message}')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 別の端末で連携していた人が、日報を読み込むための入口
  Future<void> _restore() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('連携したアカウントで日報を読み込む')),
          if (AuthService.appleAvailable)
            ListTile(leading: const Icon(Icons.apple), title: const Text('Appleでサインイン'), onTap: () => Navigator.pop(c, 'apple.com')),
          ListTile(leading: const Icon(Icons.g_mobiledata), title: const Text('Googleでサインイン'), onTap: () => Navigator.pop(c, 'google.com')),
        ]),
      ),
    );
    if (id != null) await _run(() => AuthService.signIn(id));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.ai,
        body: Column(children: [
          Expanded(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(32, 32, 32, 24),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.35), spreadRadius: 6)],
                    ),
                    child: const Icon(Icons.mic_none_rounded, size: 48, color: AppColors.ai),
                  ),
                  const SizedBox(height: 20),
                  Text('話すだけ日報', style: numberStyle(34, color: Colors.white).copyWith(letterSpacing: 2.7)),
                  const SizedBox(height: 16),
                  const Text('仕事終わりの60秒で、\n今日がまとまる。',
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 15, height: 1.8)),
                  const SizedBox(height: 24),
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
                    for (final (i, step) in ['話す', 'AIが整理', '確かめて保存'].indexed) ...[
                      if (i > 0) const Icon(Icons.arrow_forward, size: 14, color: AppColors.gold),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
                        child: Text(step, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ]),
                ]),
              ),
            ),
          ),
          Container(
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 8),
            child: SafeArea(
              top: false,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FilledButton(
                  onPressed: _busy ? null : () => _run(AuthService.startAnonymously),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  child: Text(_busy ? '準備しています…' : 'はじめる', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 16),
                const Text('登録やログインは不要です。\n機種変更に備えたいときは、あとで設定から連携できます。',
                    textAlign: TextAlign.center, style: TextStyle(color: AppColors.sub, fontSize: 13, height: 1.7)),
                const SizedBox(height: 12),
                Wrap(alignment: WrapAlignment.center, children: [
                  const Text('はじめると', style: TextStyle(color: AppColors.sub, fontSize: 12)),
                  _link(context, '利用規約', TermsKind.terms),
                  const Text('と', style: TextStyle(color: AppColors.sub, fontSize: 12)),
                  _link(context, 'プライバシーポリシー', TermsKind.privacy),
                  const Text('に同意したものとみなされます。', style: TextStyle(color: AppColors.sub, fontSize: 12)),
                ]),
                const SizedBox(height: 12),
                const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.lock_outline, size: 16, color: AppColors.ok),
                  SizedBox(width: 6),
                  Text('日報はあなただけが見られます', style: TextStyle(color: AppColors.sub, fontSize: 12)),
                ]),
                // モックにはないが、入れ直した人が日報を取り戻す入口として残す
                TextButton(onPressed: _busy ? null : _restore, child: const Text('以前の日報を引き継ぐ（連携済みの方）', style: TextStyle(fontSize: 13))),
              ]),
            ),
          ),
        ]),
      );

  Widget _link(BuildContext context, String label, TermsKind kind) => GestureDetector(
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TermsScreen(kind: kind))),
        child: Text(label, style: const TextStyle(color: AppColors.ai, fontSize: 12, decoration: TextDecoration.underline)),
      );
}
