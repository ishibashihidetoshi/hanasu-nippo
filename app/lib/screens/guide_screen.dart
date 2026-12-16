import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth_service.dart';
import '../providers.dart';
import '../theme.dart';

/// 始め方ガイド（2枚）。「はじめる」の直後に、初回だけ出す
class GuideScreen extends ConsumerStatefulWidget {
  const GuideScreen({super.key});

  @override
  ConsumerState<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends ConsumerState<GuideScreen> {
  final _pages = PageController();
  var _page = 0;
  var _busy = false;

  void _say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// ガイドを閉じる。二度と出さない
  Future<void> _finish({bool record = true, int tab = 0}) async {
    ref.read(openRecorderProvider.notifier).state = record;
    ref.read(tabProvider.notifier).state = tab;
    await ref.read(settingsProvider.notifier).setGuideDone();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } on FirebaseAuthException catch (e) {
      // 自分でやめたときは何も出さない
      if (!const {'canceled', 'web-context-canceled', 'user-cancelled'}.contains(e.code) && mounted) _say('できませんでした：${e.message}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 今の（匿名の）アカウントに連携する。ユーザーIDは変わらない
  Future<void> _link(String providerId) => _run(() async {
    try {
      await AuthService.link(providerId);
      if (mounted) _say('連携しました。機種変更しても日報を引き継げます');
    } on AlreadyUsedException {
      if (mounted) _say('このアカウントは別の端末で使われています。以前の日報を見るなら「連携済みのアカウントでログイン」を使ってください');
    }
  });

  /// 以前の日報がある方：連携済みのアカウントにサインインする（link ではない）
  Future<void> _signIn() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('連携済みのアカウントでログイン', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            if (AuthService.appleAvailable)
              ListTile(leading: const Icon(Icons.apple), title: const Text('Appleでログイン'), onTap: () => Navigator.pop(c, 'apple.com')),
            ListTile(leading: const Icon(Icons.g_mobiledata), title: const Text('Googleでログイン'), onTap: () => Navigator.pop(c, 'google.com')),
          ],
        ),
      ),
    );
    if (id == null) return;
    await _run(() async {
      final isNew = await AuthService.signIn(id);
      await reloadForSignedInUser(ref);
      _say(isNew ? 'このアカウントには以前の日報がありませんでした。このまま始めます' : '以前の日報を読み込みました');
      await _finish(record: false, tab: isNew ? 0 : 1);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 24),
              for (var i = 0; i < 2; i++)
                Container(
                  width: i == _page ? 20 : 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(color: i == _page ? AppColors.ai : AppColors.field, borderRadius: BorderRadius.circular(4)),
                ),
              const Spacer(),
              // スキップはホームへ（いきなりマイクの許可を聞かない）
              TextButton(
                onPressed: _busy ? null : () => _finish(record: false),
                child: const Text('スキップ', style: TextStyle(fontSize: 15)),
              ),
              const SizedBox(width: 8),
            ],
          ),
          Expanded(
            child: PageView(controller: _pages, onPageChanged: (p) => setState(() => _page = p), children: [_first(), _second()]),
          ),
        ],
      ),
    ),
  );

  Widget _pageBody(List<Widget> children) => ListView(padding: const EdgeInsets.fromLTRB(24, 16, 24, 24), children: children);

  static const _h = TextStyle(fontSize: 24, fontWeight: FontWeight.w700, height: 1.5);
  static const _p = TextStyle(color: AppColors.sub, fontSize: 15, height: 1.8);

  Widget _mainButton(String label, VoidCallback? onPressed) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
    child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
  );

  Widget _first() => _pageBody([
    const Text('話すだけで、日報ができます。', style: _h),
    const SizedBox(height: 12),
    const Text('今日やったこと・売上・明日の予定を話すと、AIが項目ごとに整理します。', style: _p),
    const SizedBox(height: 20),
    // 例はすべて架空のもの
    AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.iconBg, borderRadius: BorderRadius.circular(12)),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.mic_none_rounded, size: 20, color: AppColors.ai),
                SizedBox(width: 8),
                Expanded(child: Text('「今日は3名施術、売上2万1千円…」', style: TextStyle(fontSize: 14, height: 1.6))),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Icon(Icons.arrow_downward_rounded, color: AppColors.gold),
          ),
          const Text('雨の日のキャンセル対策を決めた日', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: _Fact(dot: AppColors.ok, label: '売上', value: '¥21,000'),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: _Fact(dot: AppColors.caution, label: '次の予定', value: '15日 10:00'),
              ),
            ],
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    const Row(
      children: [
        Icon(Icons.edit_outlined, size: 18, color: AppColors.sub),
        SizedBox(width: 6),
        Text('違うところは、あとから直せます。', style: _p),
      ],
    ),
    const SizedBox(height: 32),
    _mainButton('次へ', () => _pages.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut)),
  ]);

  Widget _second() {
    final user = ref.watch(authProvider).valueOrNull;
    final linked = user == null ? <String>{} : AuthService.linkedProviders(user);
    Widget linkButton(String id, String label, IconData icon, {bool dark = false}) {
      final done = linked.contains(id);
      final style = dark
          ? FilledButton.styleFrom(backgroundColor: Colors.black, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52))
          : OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              side: const BorderSide(color: AppColors.field, width: 1.5),
            );
      final child = Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(done ? Icons.check_circle : icon, size: 22),
          const SizedBox(width: 8),
          Text(done ? '$labelで連携済み' : '$labelで連携', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ],
      );
      final onPressed = _busy || done ? null : () => _link(id);
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: dark ? FilledButton(onPressed: onPressed, style: style, child: child) : OutlinedButton(onPressed: onPressed, style: style, child: child),
      );
    }

    return _pageBody([
      const Text('機種変更しても日報を残すには', style: _h),
      const SizedBox(height: 12),
      const Text('AppleかGoogleと連携しておくと、入れ直しや機種変更のあとも日報をそのまま見られます。', style: _p),
      const SizedBox(height: 20),
      if (AuthService.appleAvailable) linkButton('apple.com', 'Apple', Icons.apple, dark: true),
      linkButton('google.com', 'Google', Icons.g_mobiledata),
      const Text(
        '連携は、あとから設定でもできます。',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.sub, fontSize: 13),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            Expanded(child: Divider(color: AppColors.line)),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text('または', style: TextStyle(color: AppColors.sub, fontSize: 13)),
            ),
            Expanded(child: Divider(color: AppColors.line)),
          ],
        ),
      ),
      Center(
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.center,
          children: [
            const Text('以前の日報がある方　', style: TextStyle(color: AppColors.sub, fontSize: 14)),
            TextButton(
              onPressed: _busy ? null : _signIn,
              child: const Text(
                '連携済みのアカウントでログイン',
                style: TextStyle(fontSize: 14, decoration: TextDecoration.underline, decorationColor: AppColors.ai),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      _mainButton('さっそく話してみる', _busy ? null : _finish),
    ]);
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.dot, required this.label, required this.value});
  final Color dot;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: AppColors.line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Dot(dot),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(color: AppColors.sub, fontSize: 12)),
          ],
        ),
        const SizedBox(height: 4),
        Text(value, style: numberStyle(18)),
      ],
    ),
  );
}
