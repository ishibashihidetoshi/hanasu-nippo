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

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final months = [for (var i = 0; i < 12; i++) DateTime(now.year, now.month - i)];
    final m = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final m in months)
            ListTile(
              title: Text('${m.year}年${m.month}月', style: numberStyle(16, weight: FontWeight.w600)),
              trailing: m == _month ? const Icon(Icons.check, color: AppColors.ai) : null,
              onTap: () => Navigator.pop(c, m),
            ),
        ]),
      ),
    );
    if (m != null) setState(() => _month = m);
  }

  void _open(SavedReport s) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => s.report != null ? ReportScreen(saved: s) : ProcessingScreen(reportId: s.id),
      ));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(reportsProvider);
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(reportsProvider.future),
          child: async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('読み込めませんでした：$e'))]),
            data: (all) {
              final items = all.where((s) => _dateOf(s).startsWith(_prefix)).toList();
              final done = [for (final s in items) if (s.report != null) s];
              final total = done.fold<int>(0, (a, s) => a + (s.report!.amountYen ?? 0));
              final count = done.fold<int>(0, (a, s) => a + (s.report!.count ?? 0));
              final noSales = done.where((s) => s.report!.amountYen == null).toList();
              return ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
                Row(children: [
                  const Expanded(child: Text('日報', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700))),
                  Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: _pickMonth,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('${_month.year}年${_month.month}月', style: numberStyle(14, weight: FontWeight.w600)),
                          const SizedBox(width: 6),
                          const Icon(Icons.expand_more, size: 18),
                        ]),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(color: AppColors.ai, borderRadius: BorderRadius.circular(22)),
                  child: Column(children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('今月の売上（記録した日の合計）', style: TextStyle(color: AppColors.paleAi, fontSize: 12)),
                          FittedBox(fit: BoxFit.scaleDown, child: Text(yen(total), style: numberStyle(32, color: Colors.white))),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        const Text('件数', style: TextStyle(color: AppColors.paleAi, fontSize: 12)),
                        Text('$count件', style: numberStyle(22, color: Colors.white)),
                      ]),
                    ]),
                    if (noSales.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Material(
                        color: AppColors.cautionBg,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _open(noSales.first),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            child: Row(children: [
                              const Icon(Icons.info_outline, size: 18, color: AppColors.caution),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text('売上の記録がない日が${noSales.length}日あります',
                                    style: const TextStyle(color: AppColors.cautionText, fontSize: 13)),
                              ),
                              const Text('入力する', style: TextStyle(color: AppColors.caution, fontWeight: FontWeight.w700, fontSize: 13)),
                            ]),
                          ),
                        ),
                      ),
                    ],
                  ]),
                ),
                const SizedBox(height: 16),
                if (items.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('この月の日報はありません', style: TextStyle(color: AppColors.sub)))),
                for (final s in items) ...[_tile(s), const SizedBox(height: 8)],
              ]);
            },
          ),
        ),
      ),
    );
  }

  Widget _tile(SavedReport s) {
    final r = s.report;
    final date = _dateOf(s).isEmpty ? null : DateTime.parse(_dateOf(s));
    final Widget detail = switch (s.status) {
      JobStatus.inProgress || JobStatus.organizing => const Tag('処理中', color: AppColors.ai, background: AppColors.iconBg, icon: Icons.autorenew),
      JobStatus.failed => const Tag('失敗', color: AppColors.danger, background: Color(0xFFFBEDE9), icon: Icons.error_outline),
      JobStatus.completed when r!.amountYen == null => const Tag('売上の記録なし', color: AppColors.caution, background: AppColors.cautionBg),
      // ¥0 もそのまま ¥0 と出す（「記録なし」とは別）
      JobStatus.completed => Text.rich(TextSpan(children: [
          TextSpan(text: yen(r!.amountYen!), style: numberStyle(13)),
          if (r.count != null) TextSpan(text: '・${r.count}件', style: const TextStyle(color: AppColors.sub, fontSize: 13)),
        ])),
    };
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _open(s),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            SizedBox(
              width: 44,
              child: date == null
                  ? null
                  : Column(children: [
                      Text('${date.day}', style: numberStyle(22).copyWith(height: 1.1)),
                      Text(weekdays[date.weekday - 1], style: const TextStyle(color: AppColors.sub, fontSize: 11)),
                    ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r?.title ?? s.error ?? '日報にしています', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                const SizedBox(height: 2),
                detail,
              ]),
            ),
            const Icon(Icons.chevron_right, color: AppColors.sub),
          ]),
        ),
      ),
    );
  }
}
