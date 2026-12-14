import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'recording_screen.dart';
import 'report_screen.dart';
import 'settings_screen.dart';

String isoDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 2. 話す（ホーム）
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const examples = [
    (Icons.check_circle_outline, '今日やった仕事'),
    (Icons.payments_outlined, '売上と件数'),
    (Icons.event_outlined, '次の予定'),
    (Icons.lightbulb_outline, '気づいたこと・困ったこと'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final yesterday = isoDate(now.subtract(const Duration(days: 1)));
    final reports = ref.watch(reportsProvider).valueOrNull ?? const <SavedReport>[];
    final y = reports.where((r) => r.report?.date == yesterday).firstOrNull;

    return Scaffold(
      appBar: AppBar(actions: [
        IconButton(
          tooltip: '設定',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
        Text(jpDate(isoDate(now)), style: numberStyle(22, color: AppColors.sub)),
        const SizedBox(height: 4),
        const Text('お疲れさまでした', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('こんなことを話してください', style: TextStyle(color: AppColors.sub)),
            const SizedBox(height: 8),
            for (final (icon, label) in examples)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [Icon(icon, size: 20, color: AppColors.ai), const SizedBox(width: 8), Text(label)]),
              ),
          ]),
        ),
        const SizedBox(height: 28),
        Center(
          child: Semantics(
            button: true,
            label: '録音をはじめる',
            child: GestureDetector(
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecordingScreen())),
              child: Container(
                width: 168,
                height: 168,
                decoration: const BoxDecoration(color: AppColors.ai, shape: BoxShape.circle),
                child: const Icon(Icons.mic, size: 76, color: Colors.white),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Center(child: Text('タップして話しはじめる', style: TextStyle(fontWeight: FontWeight.w700))),
        const SizedBox(height: 28),
        AppCard(
          onTap: y?.report == null
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReportScreen(saved: y!))),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('昨日の日報', style: TextStyle(color: AppColors.sub)),
                const SizedBox(height: 4),
                Text(y?.report?.title ?? '昨日の日報はありません', style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
            if (y?.report != null) const Icon(Icons.chevron_right),
          ]),
        ),
      ]),
    );
  }
}
