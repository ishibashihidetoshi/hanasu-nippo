import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth_service.dart';
import '../export.dart';
import '../notifications.dart';
import '../providers.dart';
import '../theme.dart';
import 'terms_screen.dart';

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
          if (ok == true) await AuthService.signIn(providerId);
          ref.invalidate(reportsProvider);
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
      await ref.read(apiProvider).deleteMyData();
      await DailyReminder.cancel();
      await AuthService.deleteAccount(); // ログアウト扱いになり、「はじめる」画面に戻る
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    });
  }

  Future<void> _toggleNotify(bool on) async {
    final s = ref.read(settingsProvider);
    var time = s.notifyTime;
    if (on) {
      final picked = await showTimePicker(context: context, initialTime: time, helpText: '毎日お知らせする時刻');
      if (picked == null) return;
      time = picked;
      if (!await DailyReminder.schedule(time)) return _say('通知が許可されていません。設定アプリから許可してください');
    } else {
      await DailyReminder.cancel();
    }
    await ref.read(settingsProvider.notifier).setNotify(on, time);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).valueOrNull ?? FirebaseAuth.instance.currentUser;
    final linked = user == null ? <String>{} : AuthService.linkedProviders(user);
    final s = ref.watch(settingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
          _header('日報の引き継ぎ'),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              linked.isEmpty
                  ? const Tag('未連携（この端末だけに保存）', color: AppColors.caution, icon: Icons.warning_amber)
                  : Tag('連携済み（${linked.map((p) => p == 'apple.com' ? 'Apple' : 'Google').join('・')}）', color: AppColors.ok, icon: Icons.check),
              const SizedBox(height: 8),
              const Text('連携しておくと、機種変更やアプリの入れ直しのあとも日報を引き継げます。', style: TextStyle(color: AppColors.sub)),
              const SizedBox(height: 12),
              // iOS では Google と並べて「Appleでサインイン」を必ず出す（App Store の審査ルール）
              if (AuthService.appleAvailable && !linked.contains('apple.com'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.black, minimumSize: const Size.fromHeight(52)),
                    onPressed: () => _link('apple.com'),
                    icon: const Icon(Icons.apple),
                    label: const Text('Appleで連携'),
                  ),
                ),
              if (!linked.contains('google.com'))
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: () => _link('google.com'),
                  icon: const Icon(Icons.g_mobiledata, size: 28),
                  label: const Text('Googleで連携'),
                ),
            ]),
          ),
          _header('録音'),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('録音の長さ（最大）'),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 30, label: Text('30秒')),
                  ButtonSegment(value: 45, label: Text('45秒')),
                  ButtonSegment(value: 60, label: Text('60秒')),
                ],
                selected: {s.recordSeconds},
                onSelectionChanged: (v) => ref.read(settingsProvider.notifier).setRecordSeconds(v.first),
              ),
            ]),
          ),
          _header('通知'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: SwitchListTile(
              title: const Text('毎日お知らせする'),
              subtitle: Text(s.notify ? '毎日 ${s.notifyTime.format(context)} に「日報を話しましょう」' : 'オフ'),
              value: s.notify,
              onChanged: _toggleNotify,
            ),
          ),
          _header('書き出し'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('日報をまとめて書き出す（PDF）'), onTap: () => _export(true)),
              ListTile(leading: const Icon(Icons.table_chart_outlined), title: const Text('日報をまとめて書き出す（CSV）'), onTap: () => _export(false)),
            ]),
          ),
          _header('データ'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              leading: const Icon(Icons.delete_forever_outlined, color: AppColors.danger),
              title: const Text('すべての日報とデータを削除', style: TextStyle(color: AppColors.danger)),
              onTap: _deleteAll,
            ),
          ),
          _header('このアプリについて'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (final (k, label) in [(TermsKind.terms, '利用規約'), (TermsKind.privacy, 'プライバシーポリシー')])
                ListTile(
                  title: Text(label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TermsScreen(kind: k))),
                ),
            ]),
          ),
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        ]),
      ),
    );
  }

  Widget _header(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(t, style: const TextStyle(color: AppColors.sub, fontWeight: FontWeight.w700)),
      );
}
