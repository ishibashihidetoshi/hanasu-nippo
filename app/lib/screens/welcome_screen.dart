import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../providers.dart';
import '../theme.dart';
import 'terms_screen.dart';

/// 1. はじめる：ログイン画面は出さず、規約に同意して「はじめる」で匿名ログインする。
/// 引き継ぎ（連携・以前の日報）は、このあとの始め方ガイド2枚目と設定から。
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  var _agreed = false;
  var _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      await ref.read(startAnonymouslyProvider)();
    } on FirebaseAuthException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('はじめられませんでした：${e.message}')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.ai,
    body: Stack(
      children: [
        // 背景の小さな星
        for (final (x, y, d, c) in const [
          (0.16, 0.12, 3.0, Colors.white),
          (0.82, 0.18, 4.0, AppColors.moon),
          (0.88, 0.33, 3.0, Colors.white),
        ])
          Align(
            alignment: Alignment(x * 2 - 1, y * 2 - 1),
            child: Container(
              width: d,
              height: d,
              decoration: BoxDecoration(color: c, shape: BoxShape.circle),
            ),
          ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(flex: 3),
                Center(child: SvgPicture.asset('assets/icon/mark.svg', width: 120, height: 120, excludeFromSemantics: true)),
                const SizedBox(height: 12),
                Container(height: 2, color: AppColors.gold.withValues(alpha: 0.85)),
                const SizedBox(height: 28),
                Text(
                  '話すだけ日報',
                  textAlign: TextAlign.center,
                  style: numberStyle(34, color: Colors.white, weight: FontWeight.w700).copyWith(letterSpacing: 34 * 0.08),
                ),
                const SizedBox(height: 16),
                const Text(
                  '今日もお疲れさまでした。\n仕事終わりの60秒で、今日がまとまる。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.paleAi, fontSize: 15, height: 1.8),
                ),
                const Spacer(flex: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    children: [
                      // 押せない、固定の表示
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Container(
                              width: 22,
                              height: 22,
                              margin: const EdgeInsets.symmetric(horizontal: 13),
                              decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(5)),
                              child: const Icon(Icons.check, size: 16, color: AppColors.ai),
                            ),
                            const Text(
                              '登録不要',
                              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: Colors.white.withValues(alpha: 0.12)),
                      Row(
                        children: [
                          Checkbox(
                            value: _agreed,
                            onChanged: (v) => setState(() => _agreed = v ?? false),
                            activeColor: AppColors.gold,
                            checkColor: AppColors.ai,
                            side: const BorderSide(color: Colors.white, width: 2),
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            semanticLabel: '利用規約とプライバシーポリシーに同意',
                          ),
                          Expanded(
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _link('利用規約', TermsKind.terms),
                                const Text('と', style: _white),
                                _link('プライバシーポリシー', TermsKind.privacy),
                                GestureDetector(
                                  onTap: () => setState(() => _agreed = !_agreed),
                                  child: const Text('に同意', style: _white),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _agreed && !_busy ? _start : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(58),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.ai,
                    disabledBackgroundColor: Colors.white.withValues(alpha: 0.22),
                    disabledForegroundColor: Colors.white.withValues(alpha: 0.75),
                  ),
                  child: Text(_busy ? '準備しています…' : 'はじめる', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  static const _white = TextStyle(color: Colors.white, fontSize: 14, height: 1.6);

  Widget _link(String label, TermsKind kind) => GestureDetector(
    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TermsScreen(kind: kind))),
    child: Text(
      label,
      style: const TextStyle(
        color: AppColors.moon,
        fontSize: 14,
        height: 1.6,
        decoration: TextDecoration.underline,
        decorationColor: AppColors.moon,
      ),
    ),
  );
}
