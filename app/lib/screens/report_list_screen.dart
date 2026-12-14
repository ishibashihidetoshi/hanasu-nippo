import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'processing_screen.dart';
import 'report_screen.dart';

/// 7. 日報一覧：月ごと。「¥0」と「売上の記録なし」は分けて表示する。
class ReportListScreen extends ConsumerStatefulWidget {
  const ReportListScreen({super.key});

  @override
  ConsumerState<ReportListScreen> createState() => _ReportListScreenState();
}

class _ReportListScreenState extends ConsumerState<ReportListScreen> {
  var _month = DateTime(DateTime.now().year, DateTime.now().month);

  String get _prefix => '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  /// 日報の日付（処理中なら受付日時）で月に振り分ける
  String _dateOf(SavedReport s) => s.report?.date ?? (s.createdAt.length >= 10 ? s.createdAt.substring(0, 10) : '');

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(reportsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('日報')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(reportsProvider.future),
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('読み込めませんでした：$e'))]),
          data: (all) {
            final items = all.where((s) => _dateOf(s).startsWith(_prefix)).toList();
            final reports = [for (final s in items) if (s.report != null) s.report!];
            final total = reports.fold<int>(0, (a, r) => a + (r.amountYen ?? 0));
            final count = reports.fold<int>(0, (a, r) => a + (r.count ?? 0));
            final noSales = reports.where((r) => r.amountYen == null).length;
            return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                IconButton(
                  tooltip: '前の月',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
                ),
                Text('${_month.year}年${_month.month}月', style: numberStyle(20)),
                IconButton(
                  tooltip: '次の月',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
                ),
              ]),
              AppCard(
                child: Row(children: [
                  Expanded(child: _stat('今月の売上', yen(total))),
                  Expanded(child: _stat('件数', '$count件')),
                ]),
              ),
              if (noSales > 0) ...[
                const SizedBox(height: 12),
                AppCard(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    const Icon(Icons.help_outline, color: AppColors.caution),
                    const SizedBox(width: 8),
                    Expanded(child: Text('売上の記録がない日が$noSales日あります。合計には入っていません。日報を開いて「直す」から追加できます。')),
                  ]),
                ),
              ],
              const SizedBox(height: 16),
              if (items.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('この月の日報はありません')),
              for (final s in items) ...[_tile(s), const SizedBox(height: 10)],
            ]);
          },
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: AppColors.sub)),
        Text(value, style: numberStyle(24)),
      ]);

  Widget _tile(SavedReport s) {
    final r = s.report;
    final Widget trailing = switch (s.status) {
      JobStatus.inProgress || JobStatus.organizing => const Tag('処理中', color: AppColors.ai, icon: Icons.autorenew),
      JobStatus.failed => const Tag('失敗', color: AppColors.danger, icon: Icons.error_outline),
      JobStatus.completed when r!.amountYen == null => const Tag('売上の記録なし', color: AppColors.caution),
      JobStatus.completed => Text(yen(r!.amountYen!), style: numberStyle(16)), // ¥0 もそのまま ¥0 と出す
    };
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => r != null ? ReportScreen(saved: s) : ProcessingScreen(reportId: s.id),
      )),
      child: Row(children: [
        SizedBox(width: 88, child: Text(_dateOf(s).isEmpty ? '' : jpDate(_dateOf(s)), style: numberStyle(14))),
        Expanded(child: Text(r?.title ?? s.error ?? '日報にしています', maxLines: 2, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 8),
        trailing,
      ]),
    );
  }
}
