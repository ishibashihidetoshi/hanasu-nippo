import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'processing_screen.dart';
import 'report_screen.dart';

/// 今週（月曜はじまり）／先週／それより前
enum WeekGroup {
  thisWeek('今週'),
  lastWeek('先週'),
  older('それより前');

  const WeekGroup(this.label);
  final String label;

  static WeekGroup of(DateTime day, DateTime today) {
    final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1));
    final d = DateTime(day.year, day.month, day.day);
    if (!d.isBefore(monday)) return thisWeek;
    if (!d.isBefore(DateTime(monday.year, monday.month, monday.day - 7))) return lastWeek;
    return older;
  }
}

/// 7. 日報一覧：月ごと。1日1行で、今週／先週／それより前に区切る。「¥0」と「売上の記録なし」は分けて表示する。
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

  /// できあがった日報は確認画面、処理中（付け足し中も）は進み具合の画面を開く
  void _open(SavedReport s) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => s.status == JobStatus.completed && s.report != null ? ReportScreen(saved: s) : ProcessingScreen(reportId: s.id),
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
              final withSales = done.where((s) => s.report!.amountYen != null).toList();
              final total = withSales.fold<int>(0, (a, s) => a + s.report!.amountYen!);
              final noSales = done.where((s) => s.report!.amountYen == null).toList();
              final today = DateTime.now();
              final groups = <WeekGroup, List<SavedReport>>{};
              for (final s in items) {
                final d = _dateOf(s);
                groups.putIfAbsent(d.isEmpty ? WeekGroup.older : WeekGroup.of(DateTime.parse(d), today), () => []).add(s);
              }
              return ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
                const Text('日報一覧', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: _pickMonth,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('${_month.year}年${_month.month}月', style: numberStyle(18, weight: FontWeight.w600)),
                          const SizedBox(width: 6),
                          const Icon(Icons.expand_more, size: 22),
                          const SizedBox(width: 4),
                          const Text('月を変える', style: TextStyle(fontSize: 14, color: AppColors.sub)),
                        ]),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(color: AppColors.ai, borderRadius: BorderRadius.circular(22)),
                  child: Column(children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('今月の売上', style: TextStyle(color: AppColors.paleAi, fontSize: 16)),
                          FittedBox(fit: BoxFit.scaleDown, child: Text(yen(total), style: numberStyle(34, color: Colors.white))),
                        ]),
                      ),
                      Text('${withSales.length}日分', style: numberStyle(20, color: Colors.white)),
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
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            child: Row(children: [
                              const Icon(Icons.info_outline, size: 20, color: AppColors.caution),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text('売上の記録がない日が${noSales.length}日あります', style: const TextStyle(color: AppColors.cautionText, fontSize: 16)),
                              ),
                              const Text('入力する', style: TextStyle(color: AppColors.caution, fontWeight: FontWeight.w700, fontSize: 16)),
                            ]),
                          ),
                        ),
                      ),
                    ],
                  ]),
                ),
                if (items.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('この月の日報はありません', style: TextStyle(color: AppColors.sub, fontSize: 16)))),
                for (final g in WeekGroup.values)
                  if (groups[g] case final list?) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                      child: Text(g.label, style: const TextStyle(color: AppColors.sub, fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                    Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      clipBehavior: Clip.antiAlias,
                      child: Column(children: [
                        for (final (i, s) in list.indexed) ...[
                          if (i > 0) const Divider(color: AppColors.line, height: 1, indent: 16, endIndent: 16),
                          _tile(s),
                        ],
                      ]),
                    ),
                  ],
              ]);
            },
          ),
        ),
      ),
    );
  }

  /// 1日1行：日付（大）・曜日・タイトル・売上
  Widget _tile(SavedReport s) {
    final r = s.report;
    final date = _dateOf(s).isEmpty ? null : DateTime.parse(_dateOf(s));
    final Widget detail = switch (s.status) {
      JobStatus.inProgress || JobStatus.organizing => const Tag('処理中', color: AppColors.ai, background: AppColors.iconBg, icon: Icons.autorenew),
      JobStatus.failed => const Tag('失敗', color: AppColors.danger, background: Color(0xFFFBEDE9), icon: Icons.error_outline),
      JobStatus.completed when r!.amountYen == null => const Tag('売上の記録なし', color: AppColors.caution, background: AppColors.cautionBg),
      // ¥0 もそのまま ¥0 と出す（「記録なし」とは別）
      JobStatus.completed => Text(yen(r!.amountYen!), style: numberStyle(20)),
    };
    return InkWell(
      onTap: () => _open(s),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(children: [
          SizedBox(
            width: 48,
            child: date == null
                ? null
                : Column(children: [
                    Text('${date.day}', style: numberStyle(28).copyWith(height: 1.1)),
                    Text(weekdays[date.weekday - 1], style: const TextStyle(color: AppColors.sub, fontSize: 14)),
                  ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(r?.title ?? s.error ?? '日報にしています', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, height: 1.4)),
          ),
          const SizedBox(width: 8),
          detail,
        ]),
      ),
    );
  }
}
