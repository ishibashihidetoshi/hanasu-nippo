import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../export.dart';
import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'report_screen.dart' show ReportScreenFormat;

/// 6. 保存完了・共有
class SavedScreen extends ConsumerWidget {
  const SavedScreen({super.key, required this.report});
  final Report report;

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
    final text = reportText(report);
    final name = '日報_${report.date}';
    Future<void> run(Future<void> Function() f) async {
      try {
        await f();
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('できませんでした：$e')));
      }
    }

    final actions = [
      (Icons.copy_rounded, AppColors.ai, AppColors.iconBg, '全文をコピー', 'タイトル・日付つきの文章で', () async {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('コピーしました')));
      }),
      (Icons.picture_as_pdf_outlined, AppColors.danger, const Color(0xFFFBEDE9), 'PDFで保存', '「ファイル」アプリに保存・印刷', () => run(() => sharePdf([report], name))),
      (Icons.description_outlined, AppColors.insight, const Color(0xFFEFEDF6), 'テキストファイルで保存', 'メモ帳や他のアプリで開ける形', () => run(() => shareTextFile(text, '$name.txt'))),
      (Icons.ios_share, AppColors.memo, AppColors.iconBg, 'その他のアプリで共有', 'LINE・メール・Slack・メモなど', () => run(() => shareText(text))),
    ];

    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 32, 20, 24), children: [
          Center(
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(color: AppColors.okBg, shape: BoxShape.circle),
              child: const CircleAvatar(radius: 28, backgroundColor: AppColors.ok, child: Icon(Icons.check, color: Colors.white, size: 30)),
            ),
          ),
          const SizedBox(height: 12),
          const Center(child: Text('保存しました', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
          const SizedBox(height: 20),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(jpFullDate(report.date), style: numberStyle(14, color: AppColors.sub, weight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(report.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(summary(report), style: const TextStyle(color: AppColors.sub, fontSize: 13)),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 24, 4, 8),
            child: Text('日報を送る・残す', style: TextStyle(color: AppColors.sub, fontSize: 13, fontWeight: FontWeight.w700)),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Column(children: [
              for (final (i, (icon, color, bg, label, sub, onTap)) in actions.indexed) ...[
                if (i > 0) const Divider(color: AppColors.line, height: 1),
                InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                        child: Icon(icon, color: color, size: 20),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                          Text(sub, style: const TextStyle(color: AppColors.sub, fontSize: 12)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: () {
              ref.read(tabProvider.notifier).state = 1;
              Navigator.of(context).popUntil((r) => r.isFirst);
            },
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            child: const Text('日報一覧へ', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ]),
      ),
    );
  }
}
