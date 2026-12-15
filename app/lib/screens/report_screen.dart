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
  var _edited = false; // この画面で項目を直したか（付け足すと作り直されるので、確かめる）
  var _transcriptOpen = false;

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
    _edited = true;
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
      if (mounted) await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => SavedScreen(saved: widget.saved.withReport(_r))));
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

  void _say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// 「続けて話す（付け足す）」：同じ日報に録音を足す。直した項目は作り直されるので、先に確かめる
  Future<void> _appendMore() async {
    final usage = await ref.read(usageProvider.future).catchError((_) => const Usage(used: 0, limit: 1));
    if (!mounted) return;
    if (usage.left == 0) return _say('今日の上限に達しました。明日また話してください。');
    if (_edited) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('直したところは作り直されます'),
          content: const Text('付け足すと、話した内容から日報を作り直します。この画面で直したところは上書きされます。続けますか？', style: TextStyle(fontSize: 16)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('やめる')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('上書きして続ける')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      _applyEdit();
      _r = _r.copyWith(memo: _memo.text.trim());
      _saving = true;
    });
    try {
      // メモは作り直しても残るので、先に保存しておく
      if (_r.memo != widget.saved.report!.memo) await ref.read(apiProvider).updateReport(widget.saved.id, _r);
      if (mounted) await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => RecordingScreen(appendTo: widget.saved.withReport(_r))));
    } catch (e) {
      if (mounted) _say('付け足せませんでした：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final canAppend = widget.saved.secondsLeft >= 5;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 150,
        leading: TextButton.icon(
          onPressed: _saving ? null : (widget.isNew ? _rerecord : () => Navigator.of(context).pop()),
          icon: const Icon(Icons.chevron_left),
          label: Text(widget.isNew ? '録音に戻る' : '戻る', style: const TextStyle(fontSize: 16)),
        ),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), children: [
        const Text('内容を確かめてください', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('違うところは「直す」を押してください', style: TextStyle(color: AppColors.sub, fontSize: 16, height: 1.6)),
        const SizedBox(height: 4),
        Text('${jpFullDate(r.date)}の日報', style: numberStyle(16, color: AppColors.sub, weight: FontWeight.w600)),
        if (r.corrections.isNotEmpty) ...[
          const SizedBox(height: 10),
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
        _section(Section.title, 'タイトル', r.title, Text(r.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.5))),
        _section(Section.done, '今日やったこと', r.done.map((e) => '・$e').join('\n'), _bullets(r.done)),
        _section(Section.sales, '売上（件数）', salesText(r), _salesView(r)),
        _section(Section.plans, '明日の予定', r.nextPlans.map((e) => '・$e').join('\n'), _plansView(r)),
        _section(Section.insights, '気づき', r.insights.join('\n'), _bullets(r.insights)),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.fromLTRB(18, 12, 12, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('メモ', style: TextStyle(color: AppColors.sub, fontSize: 16, fontWeight: FontWeight.w700))),
              _textButton(Icons.copy_rounded, 'コピー', 'メモをコピー', () => _copy(_memo.text)),
            ]),
            const Text('自由に書けます。AIは触りません。', style: TextStyle(color: AppColors.sub, fontSize: 14)),
            const SizedBox(height: 8),
            TextField(
              controller: _memo,
              maxLines: null,
              minLines: 3,
              style: const TextStyle(fontSize: 16),
              decoration: InputDecoration(
                hintText: '例：駐車場の白線が消えかけている',
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.field, width: 1.5)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _transcriptOpen = !_transcriptOpen),
            icon: Icon(_transcriptOpen ? Icons.expand_less : Icons.expand_more),
            label: Text(_transcriptOpen ? '話した内容を閉じる' : '話した内容を見る', style: const TextStyle(fontSize: 16)),
          ),
        ),
        if (_transcriptOpen)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppColors.iconBg, borderRadius: BorderRadius.circular(16)),
            child: SelectableText('「${widget.saved.transcript ?? '（ありません）'}」', style: const TextStyle(fontSize: 16, height: 1.7)),
          ),
      ]),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [BoxShadow(color: AppColors.line, offset: Offset(0, -1))],
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
              child: Text(_saving ? '保存しています…' : 'この内容で保存する', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: _saving || !canAppend ? null : _appendMore,
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(64), side: const BorderSide(color: AppColors.ai, width: 1.5)),
              child: Text(canAppend ? '続けて話す（付け足す）' : '合わせて${SavedReport.maxTotalSeconds}秒まで話しました',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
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
            : FittedBox(fit: BoxFit.scaleDown, child: Text(yen(r.amountYen!), style: numberStyle(40))),
        if (r.count != null) Text('${r.count}件', style: const TextStyle(color: AppColors.sub, fontSize: 18)),
      ]);

  Widget _plansView(Report r) {
    if (r.nextPlans.isEmpty) return const Text('（なし）', style: TextStyle(color: AppColors.sub, fontSize: 16));
    final first = r.nextPlans.first;
    final (day, time) = first.when == null ? (null, null) : ReportScreenFormat.splitWhen(first.when!);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (day != null) Text(time == null ? day : '$day $time', style: numberStyle(22).copyWith(height: 1.3)),
      Text(first.content, style: const TextStyle(fontSize: 18, height: 1.5)),
      for (final p in r.nextPlans.skip(1)) Text('・$p', style: const TextStyle(fontSize: 16, height: 1.6)),
    ]);
  }

  Widget _bullets(List<Object> items) => items.isEmpty
      ? const Text('（なし）', style: TextStyle(color: AppColors.sub, fontSize: 16))
      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final e in items) Padding(padding: const EdgeInsets.symmetric(vertical: 1), child: Text('・$e', style: const TextStyle(fontSize: 18, height: 1.6))),
        ]);

  Widget _textButton(IconData icon, String label, String semantics, VoidCallback onPressed) => Semantics(
        label: semantics,
        button: true,
        excludeSemantics: true,
        child: TextButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          style: TextButton.styleFrom(minimumSize: const Size(64, 48), backgroundColor: AppColors.iconBg),
        ),
      );

  /// 1項目の行：項目名と、コピー・直す（文字つき）。中身はその下に大きく
  Widget _section(Section s, String label, String copyText, Widget view) {
    final editing = _editing == s;
    final body = !editing
        ? view
        : s == Section.sales
            ? Row(children: [
                Expanded(child: _input(_a, '売上（円）', '記録なしは空欄', TextInputType.number)),
                const SizedBox(width: 8),
                Expanded(child: _input(_b, '件数', '', TextInputType.number)),
              ])
            : _input(_a, null, s == Section.plans ? '1行に1つ。「日時 / 内容」' : (s == Section.title ? null : '1行に1つ'), TextInputType.multiline);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
        padding: const EdgeInsets.fromLTRB(18, 10, 12, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label, style: const TextStyle(color: AppColors.sub, fontSize: 16, fontWeight: FontWeight.w700))),
            if (!editing) ...[
              _textButton(Icons.copy_rounded, 'コピー', '$labelをコピー', () => _copy(copyText)),
              const SizedBox(width: 6),
              _textButton(Icons.edit_outlined, '直す', '$labelを直す', () => _startEdit(s)),
            ] else
              FilledButton(onPressed: () => setState(_applyEdit), style: FilledButton.styleFrom(minimumSize: const Size(80, 48)), child: const Text('決定', style: TextStyle(fontSize: 16))),
          ]),
          const SizedBox(height: 6),
          body,
        ]),
      ),
    );
  }

  Widget _input(TextEditingController c, String? label, String? hint, TextInputType type) => TextField(
        controller: c,
        autofocus: true,
        keyboardType: type,
        maxLines: type == TextInputType.multiline ? null : 1,
        style: const TextStyle(fontSize: 16),
        decoration: InputDecoration(labelText: label, hintText: hint),
      );
}
