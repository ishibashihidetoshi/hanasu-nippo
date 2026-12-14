import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../export.dart';
import '../models.dart';
import '../theme.dart';

/// 6. 保存完了・共有
class SavedScreen extends StatelessWidget {
  const SavedScreen({super.key, required this.report});
  final Report report;

  @override
  Widget build(BuildContext context) {
    final text = reportText(report);
    final name = '日報_${report.date}';
    Future<void> run(Future<void> Function() f) async {
      try {
        await f();
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('できませんでした：$e')));
      }
    }

    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, title: const Text('保存しました')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Row(children: [
          Icon(Icons.check_circle, color: AppColors.ok),
          SizedBox(width: 8),
          Text('日報を保存しました', style: TextStyle(color: AppColors.ok, fontWeight: FontWeight.w700, fontSize: 16)),
        ]),
        const SizedBox(height: 16),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(jpDate(report.date), style: numberStyle(16, color: AppColors.sub)),
            const SizedBox(height: 4),
            Text(report.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Text('やったこと ${report.done.length}件　次の予定 ${report.nextPlans.length}件'),
            const SizedBox(height: 4),
            Text('売上：${salesText(report)}'),
          ]),
        ),
        const SizedBox(height: 20),
        _action(Icons.copy, '全文をコピー', () async {
          await Clipboard.setData(ClipboardData(text: text));
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('コピーしました')));
        }),
        _action(Icons.picture_as_pdf_outlined, 'PDFで保存', () => run(() => sharePdf([report], name))),
        _action(Icons.description_outlined, 'テキストファイルで保存', () => run(() => shareTextFile(text, '$name.txt'))),
        _action(Icons.ios_share, 'その他のアプリで共有（LINEなど）', () => run(() => shareText(text))),
        const SizedBox(height: 20),
        FilledButton(onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst), child: const Text('ホームにもどる')),
      ]),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: AppCard(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(children: [Icon(icon, color: AppColors.ai), const SizedBox(width: 12), Expanded(child: Text(label)), const Icon(Icons.chevron_right)]),
        ),
      );
}
