import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'recording_screen.dart';
import 'settings_screen.dart';

String isoDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 2. 話す（ホーム）
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const examples = [
    (AppColors.ai, '今日やったこと'),
    (AppColors.ok, '売上と件数'),
    (AppColors.caution, '明日の予定'),
    (AppColors.insight, '気づき・課題'),
  ];

  /// 昨日の日報の一言（例：¥18,000・2件／明日 10:00 予約あり）
  static String yesterdayLine(Report r) {
    final parts = <String>[
      r.amountYen == null ? '売上の記録なし' : '${yen(r.amountYen!)}${r.count == null ? '' : '・${r.count}件'}',
      if (r.nextPlans.isNotEmpty) '次：${r.nextPlans.first.when ?? ''} ${r.nextPlans.first.content}'.replaceAll('  ', ' '),
    ];
    return parts.join('／');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final yesterday = isoDate(now.subtract(const Duration(days: 1)));
    final reports = ref.watch(reportsProvider).valueOrNull ?? const <SavedReport>[];
    final y = reports.where((r) => r.report?.date == yesterday).firstOrNull?.report;
    final seconds = ref.watch(settingsProvider).recordSeconds;
    final usage = ref.watch(usageProvider).valueOrNull;
    final limited = usage != null && usage.left == 0;

    void start() {
      if (limited) return;
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecordingScreen()));
    }

    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${now.year}年 ${jpDate(isoDate(now))}', style: numberStyle(16, color: AppColors.sub)),
                const SizedBox(height: 4),
                const Text('お疲れさまでした', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
              ]),
            ),
            IconButton(
              tooltip: '設定',
              style: IconButton.styleFrom(backgroundColor: Colors.white, minimumSize: const Size(48, 48)),
              icon: const Icon(Icons.settings_outlined, color: AppColors.text),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
            ),
          ]),
          const SizedBox(height: 20),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('こんなことを話してください', style: TextStyle(color: AppColors.sub, fontSize: 13, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 3.8,
                children: [
                  for (final (color, label) in examples)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: AppColors.iconBg, borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [Dot(color), const SizedBox(width: 8), Flexible(child: Text(label, style: const TextStyle(fontSize: 14)))]),
                    ),
                ],
              ),
            ]),
          ),
          const SizedBox(height: 36),
          Center(
            child: Semantics(
              button: true,
              enabled: !limited,
              label: limited ? '今日の上限に達しました' : '押して話す。録音をはじめる',
              child: GestureDetector(
                onTap: start,
                child: Container(
                  width: 200,
                  height: 200,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.paleAi,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.gold, width: 2),
                  ),
                  child: Container(
                    decoration: BoxDecoration(color: limited ? AppColors.memo : AppColors.ai, shape: BoxShape.circle),
                    child: Icon(limited ? Icons.mic_off_outlined : Icons.mic_none_rounded, size: 72, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ExcludeSemantics(
            child: Center(
              child: Text(limited ? '今日の上限に達しました' : '押して話す', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              limited ? '日報は1日${usage.limit}回まで作れます。明日また話してください。' : '最大$seconds秒・言い間違えても大丈夫',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.sub, fontSize: 13),
            ),
          ),
          const SizedBox(height: 40),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            onTap: () => ref.read(tabProvider.notifier).state = 1,
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('昨日の日報', style: TextStyle(color: AppColors.sub, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(y == null ? '昨日の日報はありません' : yesterdayLine(y),
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
              ),
              const Icon(Icons.chevron_right, color: AppColors.sub),
            ]),
          ),
        ]),
      ),
    );
  }
}
