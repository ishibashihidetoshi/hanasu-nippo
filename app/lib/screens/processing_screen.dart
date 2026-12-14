import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'report_screen.dart';

const pollInterval = Duration(seconds: 3);

/// 4. 処理中：音声を送る → 文字にする → 日報に整理する。
/// 録音した直後は [audio] を、一覧から戻ってきたときは [reportId] を渡す。
class ProcessingScreen extends ConsumerStatefulWidget {
  const ProcessingScreen({super.key, this.audio, this.reportId}) : assert(audio != null || reportId != null);
  final File? audio;
  final String? reportId;

  @override
  ConsumerState<ProcessingScreen> createState() => _ProcessingScreenState();
}

enum _Step { upload, transcribe, organize, done }

class _ProcessingScreenState extends ConsumerState<ProcessingScreen> {
  late String? _id = widget.reportId;
  var _step = _Step.upload;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final api = ref.read(apiProvider);
    try {
      if (_id == null) {
        final audio = widget.audio!;
        try {
          final id = await api.startTranscription(await api.uploadAudio(audio));
          setState(() => _id = id);
        } finally {
          await audio.delete().catchError((_) => audio); // 端末にも声を残さない
        }
      }
      setState(() => _step = _Step.transcribe);
      _timer = Timer.periodic(pollInterval, (_) => _poll());
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  var _polling = false;

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final s = await ref.read(apiProvider).getTranscription(_id!);
      if (!mounted) return;
      switch (s.status) {
        case JobStatus.inProgress:
          setState(() => _step = _Step.transcribe);
        case JobStatus.organizing:
          setState(() => _step = _Step.organize);
        case JobStatus.failed:
          _timer?.cancel();
          setState(() => _error = s.error ?? 'うまくいきませんでした');
        case JobStatus.completed:
          _timer?.cancel();
          setState(() => _step = _Step.done);
          ref.invalidate(reportsProvider);
          await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ReportScreen(saved: s, isNew: true)));
      }
    } catch (_) {
      // 電波が途切れても、次の確認でやり直す
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('日報にしています')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('受付番号', style: TextStyle(color: AppColors.sub)),
              const SizedBox(height: 4),
              SelectableText(_id ?? '発行しています…', style: numberStyle(13, weight: FontWeight.w400)),
            ]),
          ),
          const SizedBox(height: 16),
          AppCard(
            child: Column(children: [
              _row(_Step.upload, '音声を送る'),
              _row(_Step.transcribe, '文字にする'),
              _row(_Step.organize, '日報に整理する'),
            ]),
          ),
          const SizedBox(height: 16),
          if (_error != null)
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Tag('うまくいきませんでした', color: AppColors.danger, icon: Icons.error_outline),
                const SizedBox(height: 8),
                Text(_error!),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('戻る')),
              ]),
            )
          else
            const Row(children: [
              Icon(Icons.info_outline, color: AppColors.sub),
              SizedBox(width: 8),
              Expanded(child: Text('画面を閉じても大丈夫です。できあがった日報は「日報」のタブに届きます。', style: TextStyle(color: AppColors.sub))),
            ]),
        ]),
      );

  Widget _row(_Step step, String label) {
    final (icon, color, state) = _error != null && step == _step
        ? (Icons.error_outline, AppColors.danger, '失敗')
        : step.index < _step.index
            ? (Icons.check_circle, AppColors.ok, '完了')
            : step == _step
                ? (Icons.autorenew, AppColors.ai, '進行中')
                : (Icons.radio_button_unchecked, AppColors.sub, '待機中');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        step == _step && _error == null
            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
            : Icon(icon, color: color),
        const SizedBox(width: 12),
        Expanded(child: Text(label, style: const TextStyle(fontSize: 16))),
        Text(state, style: TextStyle(color: color, fontWeight: FontWeight.w700)), // 色だけでなく文字でも状態を示す
      ]),
    );
  }
}
