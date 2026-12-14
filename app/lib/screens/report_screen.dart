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

abstract final class ReportScreenFormat {
  /// 「2026-12-15 10:00」→「15日（火）」と「10:00」に分けて大きく見せる
  static (String, String?) splitWhen(String when) {
    final m = RegExp(r'^(\d{4}-\d{2}-\d{2})\s*(.*)$').firstMatch(when);
    if (m == null) return (when, null);
    final d = DateTime.parse(m[1]!);
    return ('${d.day}日（${weekdays[d.weekday - 1]}）', m[2]!.isEmpty ? null : m[2]);
  }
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
    final sideBySide = _editing != Section.sales && _editing != Section.plans;
    final sales = _section(Section.sales, '売上', AppColors.ok, salesText(r), _salesView(r), compact: sideBySide);
    final plans = _section(Section.plans, '次の予定', AppColors.caution, r.nextPlans.map((e) => '・$e').join('\n'), _plansView(r), compact: sideBySide);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Text('${jpFullDate(r.date)}の日報', style: numberStyle(17)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
        Text(widget.isNew ? 'AIが整理しました。違うところは鉛筆のボタンで直せます。項目ごとにコピーもできます。' : '違うところは鉛筆のボタンで直せます。項目ごとにコピーもできます。',
            style: const TextStyle(color: AppColors.sub, fontSize: 13, height: 1.6)),
        if (r.corrections.isNotEmpty) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Tag(
              '聞き間違いを${r.corrections.length}か所補正（${r.corrections.map((c) => '「${c.heard}」→「${c.corrected}」').join('、')}）',
              color: AppColors.okText,
              background: AppColors.okBg,
              icon: Icons.check,
            ),
          ),
        ],
        const SizedBox(height: 12),
        _section(Section.title, 'タイトル（AIの提案）', null, r.title,
            Text(r.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, height: 1.5)), highlighted: true),
        _section(Section.done, '今日やったこと', AppColors.ai, r.done.map((e) => '・$e').join('\n'), _bullets(r.done)),
        if (sideBySide)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: sales),
                const SizedBox(width: 12),
                Expanded(child: plans),
              ]),
            ),
          )
        else ...[
          Padding(padding: const EdgeInsets.only(top: 12), child: sales),
          Padding(padding: const EdgeInsets.only(top: 12), child: plans),
        ],
        _section(Section.insights, '気づき・課題', AppColors.insight, r.insights.join('\n'), _bullets(r.insights)),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.fromLTRB(18, 12, 12, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Dot(AppColors.memo),
              const SizedBox(width: 8),
              const Expanded(child: Text('メモ', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
              SquareIconButton(icon: Icons.copy_rounded, tooltip: 'メモをコピー', onPressed: () => _copy(_memo.text)),
            ]),
            const Text('自由に書けます（話した内容以外のことも）。AIは触りません。', style: TextStyle(color: AppColors.sub, fontSize: 12)),
            const SizedBox(height: 8),
            TextField(
              controller: _memo,
              maxLines: null,
              minLines: 3,
              decoration: InputDecoration(
                hintText: '例：駐車場の白線が消えかけている',
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.field, width: 1.5)),
              ),
            ),
          ]),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _showTranscript,
            icon: const Icon(Icons.subject, size: 18),
            label: const Text('話した内容（文字起こし）を見る', style: TextStyle(fontSize: 13, decoration: TextDecoration.underline, decorationColor: AppColors.ai)),
          ),
        ),
      ]),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [BoxShadow(color: AppColors.line, offset: Offset(0, -1))],
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              child: Text(_saving ? '保存しています…' : 'この内容で保存する', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            TextButton(onPressed: _saving ? null : _rerecord, child: const Text('話し直す', style: TextStyle(fontSize: 15))),
          ]),
        ),
      ),
    );
  }

  Widget _salesView(Report r) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        r.amountYen == null
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Tag('売上の記録なし', color: AppColors.caution, background: AppColors.cautionBg, icon: Icons.help_outline),
              )
            : FittedBox(fit: BoxFit.scaleDown, child: Text(yen(r.amountYen!), style: numberStyle(28))),
        if (r.count != null) Text('${r.count}件', style: const TextStyle(color: AppColors.sub, fontSize: 13)),
      ]);

  Widget _plansView(Report r) {
    if (r.nextPlans.isEmpty) return const Text('（なし）', style: TextStyle(color: AppColors.sub));
    final first = r.nextPlans.first;
    final (day, time) = first.when == null ? (null, null) : ReportScreenFormat.splitWhen(first.when!);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (day != null) Text(time == null ? day : '$day\n$time', style: numberStyle(20).copyWith(height: 1.3)),
      Text(first.content, style: const TextStyle(color: AppColors.sub, fontSize: 13)),
      for (final p in r.nextPlans.skip(1)) Text('・$p', style: const TextStyle(fontSize: 13, height: 1.6)),
    ]);
  }

  Widget _bullets(List<Object> items) => items.isEmpty
      ? const Text('（なし）', style: TextStyle(color: AppColors.sub))
      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final e in items) Padding(padding: const EdgeInsets.symmetric(vertical: 1), child: Text('・$e', style: const TextStyle(fontSize: 14, height: 1.6))),
        ]);

  /// 1項目のカード。compact は売上・予定を横に2つ並べるときの形（ボタンを下に置く）
  Widget _section(Section s, String label, Color? dot, String copyText, Widget view, {bool compact = false, bool highlighted = false}) {
    final editing = _editing == s;
    final buttons = [
      SquareIconButton(icon: Icons.copy_rounded, tooltip: '$labelをコピー', onPressed: () => _copy(copyText)),
      const SizedBox(width: 6),
      editing
          ? FilledButton(onPressed: () => setState(_applyEdit), style: FilledButton.styleFrom(minimumSize: const Size(64, 44)), child: const Text('決定'))
          : SquareIconButton(icon: Icons.edit_outlined, tooltip: '$labelを直す', onPressed: () => _startEdit(s)),
    ];
    final header = Row(children: [
      if (dot != null) ...[Dot(dot), const SizedBox(width: 8)],
      Expanded(
        child: Text(label,
            style: TextStyle(
              fontSize: dot == null ? 12 : 14,
              fontWeight: FontWeight.w700,
              color: dot == null ? AppColors.sub : AppColors.text,
            )),
      ),
      if (!compact) ...buttons,
    ]);
    final body = !editing
        ? view
        : s == Section.sales
            ? Row(children: [
                Expanded(child: _input(_a, '売上（円）', '記録なしは空欄', TextInputType.number)),
                const SizedBox(width: 8),
                Expanded(child: _input(_b, '件数', '', TextInputType.number)),
              ])
            : _input(_a, null, s == Section.plans ? '1行に1つ。「日時 / 内容」' : (s == Section.title ? null : '1行に1つ'), TextInputType.multiline);
    final card = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: highlighted ? Border.all(color: AppColors.paleAi, width: 2) : null,
      ),
      padding: EdgeInsets.fromLTRB(compact ? 16 : 18, 12, 12, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        header,
        const SizedBox(height: 6),
        body,
        if (compact) ...[const Spacer(), const SizedBox(height: 8), Row(children: buttons)],
      ]),
    );
    return compact ? card : Padding(padding: const EdgeInsets.only(top: 12), child: card);
  }
  Widget _input(TextEditingController c, String? label, String? hint, TextInputType type) => TextField(
        controller: c,
        autofocus: true,
        keyboardType: type,
        maxLines: type == TextInputType.multiline ? null : 1,
        decoration: InputDecoration(labelText: label, hintText: hint),
      );
}
