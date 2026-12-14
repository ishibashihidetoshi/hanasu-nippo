import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';

/// AI がまとめた日報を確認し、手で直して保存する画面。
/// ponytail: 箇条書きは「1行＝1項目」の複数行入力。項目ごとの追加・削除UIは必要になったら足す
class ReportEditScreen extends ConsumerStatefulWidget {
  const ReportEditScreen({super.key, required this.reportId, required this.report});
  final String reportId;
  final Report report;

  @override
  ConsumerState<ReportEditScreen> createState() => _ReportEditScreenState();
}

class _ReportEditScreenState extends ConsumerState<ReportEditScreen> {
  late final _done = TextEditingController(text: widget.report.done.join('\n'));
  late final _amount = TextEditingController(text: widget.report.amountYen?.toString() ?? '');
  late final _count = TextEditingController(text: widget.report.count?.toString() ?? '');
  late final _plans = TextEditingController(
    text: widget.report.nextPlans.map((p) => p.when == null ? p.content : '${p.when} / ${p.content}').join('\n'),
  );
  late final _insights = TextEditingController(text: widget.report.insights.join('\n'));
  var _saving = false;

  static List<String> _lines(TextEditingController c) =>
      c.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

  Report _edited() => Report(
        date: widget.report.date,
        done: _lines(_done),
        amountYen: int.tryParse(_amount.text.replaceAll(',', '')),
        count: int.tryParse(_count.text),
        nextPlans: [
          for (final l in _lines(_plans))
            l.contains(' / ')
                ? NextPlan(when: l.split(' / ').first, content: l.split(' / ').skip(1).join(' / '))
                : NextPlan(content: l),
        ],
        insights: _lines(_insights),
      );

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).updateReport(widget.reportId, _edited());
      ref.invalidate(reportsProvider);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('保存できませんでした：$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String label, TextEditingController c, {bool multiline = true, String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextField(
          controller: c,
          maxLines: multiline ? null : 1,
          keyboardType: multiline ? TextInputType.multiline : TextInputType.number,
          decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${widget.report.date} の日報')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _field('今日やったこと（1行に1つ）', _done),
          Row(children: [
            Expanded(child: _field('売上（円）', _amount, multiline: false, hint: '話に出なければ空')),
            const SizedBox(width: 12),
            Expanded(child: _field('件数', _count, multiline: false)),
          ]),
          _field('次の予定（日時 / 内容）', _plans),
          _field('気づき・課題', _insights),
          FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? '保存中…' : '保存する')),
        ]),
      );
}
