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
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Spacer(),
              const Icon(Icons.mic_none_rounded, size: 56, color: AppColors.ai),
              const SizedBox(height: 16),
              Text('話すだけ日報',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium!.copyWith(color: AppColors.ai, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              const Text('仕事の終わりに60秒、話すだけ。\nAIが今日の日報にまとめます。',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.6, color: AppColors.sub)),
              const Spacer(),
              FilledButton(
                onPressed: _busy ? null : () => _run(AuthService.startAnonymously),
                child: Text(_busy ? '準備しています…' : 'はじめる', style: const TextStyle(fontSize: 18)),
              ),
              TextButton(onPressed: _busy ? null : _restore, child: const Text('以前の日報を引き継ぐ（連携済みの方）')),
              const SizedBox(height: 8),
              Wrap(alignment: WrapAlignment.center, children: [
                const Text('はじめると、', style: TextStyle(color: AppColors.sub, fontSize: 12)),
                _link(context, '利用規約', TermsKind.terms),
                const Text('と', style: TextStyle(color: AppColors.sub, fontSize: 12)),
                _link(context, 'プライバシーポリシー', TermsKind.privacy),
                const Text('に同意したことになります', style: TextStyle(color: AppColors.sub, fontSize: 12)),
              ]),
            ]),
          ),
        ),
      );

  Widget _link(BuildContext context, String label, TermsKind kind) => GestureDetector(
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TermsScreen(kind: kind))),
        child: Text(label, style: const TextStyle(color: AppColors.ai, fontSize: 12, decoration: TextDecoration.underline)),
      );
}
