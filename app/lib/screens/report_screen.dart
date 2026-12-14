import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../export.dart';
import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'recording_screen.dart';
import 'saved_screen.dart';

/// 5. 日報の確認・修正。各項目に「コピー」と「直す」。
class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key, required this.saved, this.isNew = false});
  final SavedReport saved;
  final bool isNew;

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

/// 直す対象の項目
enum Section { title, done, sales, plans, insights }

class _ReportScreenState extends ConsumerState<ReportScreen> {
  late Report _r = widget.saved.report!;
  Section? _editing;
  final _a = TextEditingController();
  final _b = TextEditingController();
  late final _memo = TextEditingController(text: _r.memo);
  var _saving = false;

  static List<String> _lines(String s) => s.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

  void _startEdit(Section s) {
    _applyEdit();
    _a.text = switch (s) {
      Section.title => _r.title,
      Section.done => _r.done.join('\n'),
      Section.sales => _r.amountYen?.toString() ?? '',
      Section.plans => _r.nextPlans.map((p) => p.when == null ? p.content : '${p.when} / ${p.content}').join('\n'),
      Section.insights => _r.insights.join('\n'),
    };
    _b.text = s == Section.sales ? (_r.count?.toString() ?? '') : '';
    setState(() => _editing = s);
  }

  /// 編集中の内容を日報に反映する
  void _applyEdit() {
    final s = _editing;
    if (s == null) return;
    int? num(String t) => int.tryParse(t.replaceAll(RegExp(r'[,，¥￥円件\s]'), ''));
    _r = switch (s) {
      Section.title => _r.copyWith(title: _a.text.trim()),
      Section.done => _r.copyWith(done: _lines(_a.text)),
      Section.sales => _r.copyWith(amountYen: () => num(_a.text), count: () => num(_b.text)), // 空欄は 0 ではなく「記録なし」
      Section.plans => _r.copyWith(nextPlans: [
          for (final l in _lines(_a.text))
            l.contains(' / ')
                ? NextPlan(when: l.split(' / ').first, content: l.split(' / ').skip(1).join(' / '))
                : NextPlan(content: l),
        ]),
      Section.insights => _r.copyWith(insights: _lines(_a.text)),
    };
    _editing = null;
  }

  Future<void> _save() async {
    setState(() {
      _applyEdit();
      _r = _r.copyWith(memo: _memo.text.trim());
      _saving = true;
    });
    try {
      await ref.read(apiProvider).updateReport(widget.saved.id, _r);
      ref.invalidate(reportsProvider);
      if (mounted) await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => SavedScreen(report: _r)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('保存できませんでした：$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _rerecord() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('話し直しますか？'),
        content: const Text('この日報と録音は削除されます。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('やめる')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('削除して話し直す', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(apiProvider).deleteReport(widget.saved.id);
    ref.invalidate(reportsProvider);
    if (mounted) await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const RecordingScreen()));
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('コピーしました')));
  }

  void _showTranscript() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: Container(
            width: double.infinity, // 中身が短くても横幅いっぱいに
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('文字起こし（話したまま）', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              SelectableText(widget.saved.transcript ?? '（ありません）', style: const TextStyle(height: 1.7)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = _r;
    return Scaffold(
      appBar: AppBar(title: Text(widget.isNew ? '日報ができました' : '日報')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        Text(jpDate(r.date), style: numberStyle(22, color: AppColors.sub)),
        const SizedBox(height: 8),
        _section(Section.title, 'タイトル（AIの提案）', r.title, Text(r.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        if (r.corrections.isNotEmpty) ...[
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Tag('聞き間違いを補正しました', color: AppColors.caution, icon: Icons.auto_fix_high),
              const SizedBox(height: 8),
              for (final c in r.corrections) Text('「${c.heard}」→「${c.corrected}」'),
            ]),
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: _showTranscript, icon: const Icon(Icons.subject), label: const Text('文字起こしを見る')),
        ),
        _section(Section.done, '今日やったこと', r.done.map((e) => '・$e').join('\n'), _bullets(r.done)),
        _section(
          Section.sales,
          '売上と件数',
          salesText(r),
          r.amountYen == null
              ? Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  const Tag('売上の記録なし', color: AppColors.caution, icon: Icons.help_outline),
                  if (r.count != null) Text('${r.count}件', style: numberStyle(22)),
                ])
              : Text(salesText(r), style: numberStyle(26)),
        ),
        _section(Section.plans, '次の予定', r.nextPlans.map((e) => '・$e').join('\n'), _bullets(r.nextPlans)),
        _section(Section.insights, '気づき・課題', r.insights.map((e) => '・$e').join('\n'), _bullets(r.insights)),
        const SizedBox(height: 12),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('メモ（自由に書けます。AIは触りません）', style: TextStyle(color: AppColors.sub)),
            const SizedBox(height: 8),
            TextField(controller: _memo, maxLines: null, minLines: 2, decoration: const InputDecoration(hintText: '例：次回は肩甲骨まわりを重点的に')),
          ]),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存しています…' : 'この内容で保存する', style: const TextStyle(fontSize: 17)),
        ),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: _saving ? null : _rerecord, child: const Text('話し直す')),
      ]),
    );
  }

  Widget _bullets(List<Object> items) => items.isEmpty
      ? const Text('（なし）', style: TextStyle(color: AppColors.sub))
      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final e in items) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('・$e', style: const TextStyle(height: 1.5))),
        ]);

  Widget _section(Section s, String label, String copyText, Widget view) {
    final editing = _editing == s;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(20, 12, 8, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label, style: const TextStyle(color: AppColors.sub))),
            IconButton(tooltip: '$labelをコピー', icon: const Icon(Icons.copy, size: 20), onPressed: () => _copy(copyText)),
            TextButton(
              onPressed: () => editing ? setState(_applyEdit) : _startEdit(s),
              child: Text(editing ? '決定' : '直す'),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: !editing
                ? view
                : s == Section.sales
                    ? Row(children: [
                        Expanded(child: _input(_a, '売上（円）', '記録なしは空欄', TextInputType.number)),
                        const SizedBox(width: 8),
                        Expanded(child: _input(_b, '件数', '', TextInputType.number)),
                      ])
                    : _input(_a, null, s == Section.plans ? '1行に1つ。「日時 / 内容」' : (s == Section.title ? null : '1行に1つ'), TextInputType.multiline),
          ),
        ]),
      ),
    );
  }

  Widget _input(TextEditingController c, String? label, String? hint, TextInputType type) => TextField(
        controller: c,
        autofocus: true,
        keyboardType: type,
        maxLines: type == TextInputType.multiline ? null : 1,
        decoration: InputDecoration(labelText: label, hintText: hint),
      );
}
