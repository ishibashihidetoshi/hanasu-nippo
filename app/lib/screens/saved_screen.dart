import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../export.dart';
import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'report_screen.dart';

/// 6. 保存完了：画面いっぱいで「保存しました」と見せる。次は「送る」、戻って直す道も残す。
class SavedScreen extends ConsumerWidget {
  const SavedScreen({super.key, required this.saved});
  final SavedReport saved;

  /// ¥21,000・3件／次の予定 15日 10:00
  static String summary(Report r) {
    final plan = r.nextPlans.firstOrNull;
    final when = plan?.when == null ? null : ReportScreenFormat.splitWhen(plan!.when!);
    return [
      salesText(r).replaceAll('／', '・'),
      if (plan != null) '次の予定 ${when == null ? plan.content : '${when.$1.replaceAll(RegExp('（.）'), '')}${when.$2 == null ? '' : ' ${when.$2}'}'}',
    ].join('／');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = saved.report!;
    Future<void> send() async {
      try {
        await shareText(reportText(report));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('できませんでした：$e')));
      }
    }

    void home() {
      ref.read(tabProvider.notifier).state = 0;
      Navigator.of(context).popUntil((r) => r.isFirst);
    }

    return PopScope(
      canPop: false, // 保存は済んでいるので、戻る操作はホームへ
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) home();
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Spacer(),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(color: AppColors.okBg, shape: BoxShape.circle),
                  child: const CircleAvatar(radius: 52, backgroundColor: AppColors.ok, child: Icon(Icons.check, color: Colors.white, size: 60)),
                ),
              ),
              const SizedBox(height: 24),
              const Text('保存しました', textAlign: TextAlign.center, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Text('${jpDate(report.date)}の日報', textAlign: TextAlign.center, style: numberStyle(18, color: AppColors.sub, weight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text('「${report.title}」', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, height: 1.5)),
              const SizedBox(height: 6),
              Text(summary(report), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.sub, fontSize: 16)),
              const Spacer(),
              FilledButton.icon(
                onPressed: send,
                icon: const Icon(Icons.ios_share),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
                label: const Text('LINE・メールで送る', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: home,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(64), side: const BorderSide(color: AppColors.ai, width: 1.5)),
                child: const Text('ホームに戻る', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ReportScreen(saved: saved))),
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: const Text('間違えたので戻って直す',
                    style: TextStyle(fontSize: 16, decoration: TextDecoration.underline, decorationColor: AppColors.ai)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
