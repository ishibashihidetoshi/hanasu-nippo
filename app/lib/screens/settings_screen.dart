import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth_service.dart';
import '../export.dart';
import '../push.dart';
import '../providers.dart';
import '../theme.dart';
import '../links.dart';

/// 8. 設定
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  var _busy = false;

  void _say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) _say('できませんでした：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _link(String providerId) => _run(() async {
        try {
          await AuthService.link(providerId);
          if (mounted) _say('連携しました。機種変更しても日報を引き継げます');
        } on AlreadyUsedException {
          if (!mounted) return;
          final ok = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('このアカウントは連携済みです'),
              content: const Text('別の端末で連携したアカウントです。切り替えると、そちらの日報が表示されます。\n'
                  'この端末で連携前に作った日報は見られなくなります。'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('やめる')),
                TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('切り替える')),
              ],
            ),
          );
          if (ok != true) return;
          // 連携は link、以前のアカウントへの切り替えは sign in
          final isNew = await AuthService.signIn(providerId);
          await reloadForSignedInUser(ref);
          if (mounted) _say(isNew ? 'このアカウントには以前の日報がありませんでした' : '以前の日報を読み込みました');
        }
      });

  Future<void> _export(bool pdf) => _run(() async {
        final reports = [for (final s in await ref.read(apiProvider).listReports()) if (s.report != null) s.report!]
          ..sort((a, b) => a.date.compareTo(b.date));
        if (reports.isEmpty) return _say('書き出す日報がありません');
        pdf ? await sharePdf(reports, '日報まとめ') : await shareTextFile(reportsCsv(reports), '日報まとめ.csv', mime: 'text/csv');
      });

  Future<void> _deleteAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('すべて削除しますか？'),
        content: const Text('日報・録音・文字起こしと、引き継ぎの設定がすべて削除されます。元に戻せません。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('やめる')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('すべて削除する', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      // Apple と連携していれば、先に Apple との連携を解除する。キャンセル・失敗したら、ここで止めて何も消さない
      try {
        await AuthService.revokeAppleIfLinked();
      } on AppleRevokeException catch (e) {
        return _say(e.message);
      }
      await ref.read(apiProvider).deleteMyData();
      await AuthService.deleteAccount(); // ログアウト扱いになり、「はじめる」画面に戻る
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    });
  }

  Future<void> _toggleNotify() => _run(() async {
        final api = ref.read(apiProvider);
        final on = ref.read(settingsProvider).notifyDone != true;
        if (on) {
          final r = await PushNotice.enable(api);
          if (r != PushResult.ok) return _say(r.message);
        }
        if (!on) await PushNotice.disable(api);
        await ref.read(settingsProvider.notifier).setNotifyDone(on);
      });

  Future<void> _pickSeconds() async {
    final current = ref.read(settingsProvider).recordSeconds;
    final v = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('録音の長さ（最大）', style: TextStyle(fontWeight: FontWeight.w700))),
          for (final sec in [30, 45, 60])
            ListTile(
              title: Text('$sec秒'),
              trailing: sec == current ? const Icon(Icons.check, color: AppColors.ai) : null,
              selected: sec == current,
              onTap: () => Navigator.pop(c, sec),
            ),
        ]),
      ),
    );
    if (v != null) await ref.read(settingsProvider.notifier).setRecordSeconds(v);
  }

  Future<void> _pickExport() async {
    final pdf = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('日報をまとめて書き出す', style: TextStyle(fontWeight: FontWeight.w700))),
          ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('PDF（印刷・保存用）'), onTap: () => Navigator.pop(c, true)),
          ListTile(leading: const Icon(Icons.table_chart_outlined), title: const Text('CSV（表計算ソフト用）'), onTap: () => Navigator.pop(c, false)),
        ]),
      ),
    );
    if (pdf != null) await _export(pdf);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).valueOrNull ?? FirebaseAuth.instance.currentUser;
    final linked = user == null ? <String>{} : AuthService.linkedProviders(user);
    final s = ref.watch(settingsProvider);
    final notifyOn = s.notifyDone == true;

    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, title: const Text('設定', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Expanded(child: Text('日報の引き継ぎ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                linked.isEmpty
                    ? const Tag('未連携', color: AppColors.caution, background: AppColors.cautionBg)
                    : Tag('連携済み（${linked.map((p) => p == 'apple.com' ? 'Apple' : 'Google').join('・')}）',
                        color: AppColors.okText, background: AppColors.okBg, icon: Icons.check),
              ]),
              const SizedBox(height: 10),
              Text(
                linked.isEmpty
                    ? '今はこの端末だけで使っています。アプリを消したり機種変更したりすると、日報を引き継げません。連携すると、今までの日報もそのまま引き継がれます。'
                    : '機種変更やアプリの入れ直しのあとも、同じアカウントでサインインすれば日報を引き継げます。',
                style: const TextStyle(color: AppColors.sub, fontSize: 13, height: 1.7),
              ),
              const SizedBox(height: 14),
              // iOS では Google と並べて「Appleでサインイン」を必ず出す（App Store の審査ルール）
              if (AuthService.appleAvailable && !linked.contains('apple.com'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.black, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52)),
                    onPressed: () => _link('apple.com'),
                    icon: const Icon(Icons.apple),
                    label: const Text('Appleで連携', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              if (!linked.contains('google.com'))
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.text,
                    side: const BorderSide(color: AppColors.field),
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: () => _link('google.com'),
                  icon: const CircleAvatar(
                    radius: 11,
                    backgroundColor: AppColors.iconBg,
                    child: Text('G', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ai)),
                  ),
                  label: const Text('Googleで連携', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
            ]),
          ),
          _header('使い方'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Column(children: [
              _row('録音の長さ', Text('${s.recordSeconds}秒', style: numberStyle(15, color: AppColors.sub, weight: FontWeight.w600)), _pickSeconds),
              const Divider(color: AppColors.line, height: 1),
              Semantics(
                toggled: notifyOn,
                child: _row(
                  '日報ができたら通知',
                  Text(notifyOn ? 'オン' : 'オフ', style: TextStyle(color: notifyOn ? AppColors.ok : AppColors.sub, fontWeight: FontWeight.w700)),
                  _toggleNotify,
                ),
              ),
            ]),
          ),
          _header('データ'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Column(children: [
              _row('日報をまとめて書き出す（PDF・CSV）', const Icon(Icons.chevron_right, color: AppColors.sub), _pickExport),
              const Divider(color: AppColors.line, height: 1),
              _row('すべての日報とデータを削除', null, _deleteAll, color: AppColors.danger, bold: true),
            ]),
          ),
          const SizedBox(height: 40),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final (k, label) in [(TermsKind.terms, '利用規約'), (TermsKind.privacy, 'プライバシーポリシー')])
              TextButton(
                onPressed: () => openTerms(k),
                child: Text(label, style: const TextStyle(fontSize: 13, decoration: TextDecoration.underline, decorationColor: AppColors.ai)),
              ),
          ]),
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        ]),
      ),
    );
  }

  Widget _row(String label, Widget? trailing, VoidCallback onTap, {Color color = AppColors.text, bool bold = false}) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 15, color: color, fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
            ?trailing,
          ]),
        ),
      );

  Widget _header(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(t, style: const TextStyle(color: AppColors.sub, fontSize: 13, fontWeight: FontWeight.w700)),
      );
}
