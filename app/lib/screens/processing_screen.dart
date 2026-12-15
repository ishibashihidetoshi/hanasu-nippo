import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api.dart';
import '../models.dart';
import '../providers.dart';
import '../push.dart';
import '../theme.dart';
import 'report_screen.dart';

const pollInterval = Duration(seconds: 3);

/// 4. 処理中：音声を送る → 文字にする → 日報に整理する。
/// 録音した直後は [audio] を、一覧から戻ってきたときは [reportId] を渡す。
class ProcessingScreen extends ConsumerStatefulWidget {
  const ProcessingScreen({super.key, this.audio, this.seconds, this.reportId, this.acceptedAt, this.appendTo}) : assert(audio != null || reportId != null);
  final File? audio;
  final SavedReport? appendTo; // 付け足しのとき：この日報に [audio] を足す
  final int? seconds; // 録音の長さ（表示用）
  final String? reportId;
  final DateTime? acceptedAt;

  @override
  ConsumerState<ProcessingScreen> createState() => _ProcessingScreenState();
}

enum _Step { upload, transcribe, organize, done }

class _ProcessingScreenState extends ConsumerState<ProcessingScreen> {
  late String? _id = widget.reportId ?? widget.appendTo?.id;
  late DateTime? _acceptedAt = widget.acceptedAt;
  SavedReport? _done;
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
      if (widget.audio != null) {
        final audio = widget.audio!;
        try {
          final key = await api.uploadAudio(audio);
          final append = widget.appendTo;
          final String id;
          if (append == null) {
            id = await api.startTranscription(key);
          } else {
            await api.appendAudio(append.id, key, widget.seconds ?? 1);
            id = append.id;
          }
          setState(() {
            _id = id;
            _acceptedAt = DateTime.now();
          });
          ref.invalidate(usageProvider);
          _askNotifyOnce();
        } finally {
          await audio.delete().catchError((_) => audio); // 端末にも声を残さない
        }
      }
      setState(() => _step = _Step.transcribe);
      _timer = Timer.periodic(pollInterval, (_) => _poll());
    } on ApiException catch (e) {
      setState(() => _error = e.isDailyLimit ? '今日の上限に達しました。明日またお試しください。' : e.message);
    } catch (e) {
      setState(() => _error = '送れませんでした。電波のよいところで、もう一度お試しください。');
    }
  }

  /// 初めて日報を作るときだけ「できたら通知してよいか」を聞く
  Future<void> _askNotifyOnce() async {
    if (ref.read(settingsProvider).notifyDone != null) return;
    final r = await PushNotice.enable(ref.read(apiProvider));
    await ref.read(settingsProvider.notifier).setNotifyDone(r == PushResult.ok);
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
        case JobStatus.completed when widget.appendTo != null && s.error != null:
          _timer?.cancel(); // 付け足しの失敗：前の日報はそのまま
          setState(() => _error = s.error);
        case JobStatus.completed:
          _timer?.cancel();
          setState(() {
            _step = _Step.done;
            _done = s;
          });
          ref.invalidate(reportsProvider);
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

  void _toList() {
    ref.read(tabProvider.notifier).state = 1;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  /// 付け足せなかったとき：前のままの日報を取り直して、確認画面に戻る
  Future<void> _backToReport() async {
    var saved = widget.appendTo!;
    try {
      saved = await ref.read(apiProvider).getTranscription(saved.id);
    } catch (_) {}
    if (mounted) await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ReportScreen(saved: saved)));
  }

  String _hhmm(DateTime t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final sec = widget.seconds;
    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Text(widget.appendTo != null ? '日報に付け足しています' : '日報にしています', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            ref.watch(settingsProvider).notifyDone == true ? '画面を閉じても大丈夫です。\nできあがったら通知でお知らせします。' : '画面を閉じても大丈夫です。\nできあがった日報は「日報一覧」タブに届きます。',
            style: TextStyle(color: AppColors.sub, fontSize: 14, height: 1.7),
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            decoration: BoxDecoration(color: AppColors.ai, borderRadius: BorderRadius.circular(22)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '受付番号',
                        style: TextStyle(color: AppColors.paleAi, fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      Text(_id == null ? '----' : receiptNoOf(_id!), style: numberStyle(40, color: Colors.white).copyWith(letterSpacing: 2)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text(
                      '受付',
                      style: TextStyle(color: AppColors.paleAi, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(_acceptedAt == null ? '--:--' : _hhmm(_acceptedAt!), style: numberStyle(20, color: Colors.white)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Column(
              children: [
                _row(_Step.upload, '音声を送る', sec == null ? '録音した音声' : '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')} の音声'),
                const Divider(color: AppColors.line, height: 1),
                _row(_Step.transcribe, '文字にする', 'ふつう 20〜40秒'),
                const Divider(color: AppColors.line, height: 1),
                _row(_Step.organize, '日報に整理する', 'AIが項目ごとに分けます'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_error != null)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Tag('うまくいきませんでした', color: AppColors.danger, icon: Icons.error_outline),
                  const SizedBox(height: 8),
                  Text(_error!, style: const TextStyle(height: 1.6)),
                ],
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: AppColors.cautionBg, borderRadius: BorderRadius.circular(18)),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 20, color: AppColors.caution),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text('売上や予定の数字は、あとで確認画面で直せます。', style: TextStyle(color: AppColors.cautionText, fontSize: 13, height: 1.6)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 32),
          if (_error != null && widget.appendTo != null)
            FilledButton(
              onPressed: _backToReport,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
              child: const Text('日報に戻る', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            )
          else
            FilledButton(
              onPressed: _done == null
                  ? null
                  : () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ReportScreen(saved: _done!, isNew: true))),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              child: Text(_done == null ? 'できあがるまでお待ちください' : 'できあがりを見る', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _toList,
            child: const Text('一覧へ戻る', style: TextStyle(fontSize: 15)),
          ),
        ],
      ),
    );
  }

  Widget _row(_Step step, String label, String note) {
    final failed = _error != null && step == _step;
    final done = step.index < _step.index;
    final running = step == _step && _error == null;
    final (state, color) = failed
        ? ('失敗', AppColors.danger)
        : done
        ? ('完了', AppColors.ok)
        : running
        ? ('処理中', AppColors.ai)
        : ('待ち', AppColors.sub);
    final Widget mark = failed
        ? const Icon(Icons.error, color: AppColors.danger, size: 32)
        : done
        ? const CircleAvatar(
            radius: 16,
            backgroundColor: AppColors.ok,
            child: Icon(Icons.check, color: Colors.white, size: 18),
          )
        : running
        ? const SizedBox.square(dimension: 32, child: CircularProgressIndicator(strokeWidth: 3, backgroundColor: AppColors.paleAi))
        : const Icon(Icons.radio_button_unchecked, color: AppColors.field, size: 32);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          mark,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: done || running ? AppColors.text : AppColors.sub),
                ),
                Text(note, style: const TextStyle(fontSize: 12, color: AppColors.sub)),
              ],
            ),
          ),
          Text(
            state,
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ), // 色だけでなく文字でも状態を示す
        ],
      ),
    );
  }
}
