import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'processing_screen.dart';
import 'report_screen.dart';

/// 3. 録音中：開いたらすぐ録音を始める。設定の長さで自動的に止まる。
/// [appendTo] を渡すと、その日報への付け足し（合わせて120秒まで）になる。
class RecordingScreen extends ConsumerStatefulWidget {
  const RecordingScreen({super.key, this.appendTo});
  final SavedReport? appendTo;

  @override
  ConsumerState<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends ConsumerState<RecordingScreen> {
  late final _recorder = ref.read(recorderProvider)();
  Timer? _timer;
  StreamSubscription<Amplitude>? _amp;
  var _seconds = 0;
  var _paused = false; // 「やめる」の確認を出しているあいだは止めておく
  final _levels = List<double>.filled(28, 0.05, growable: true); // 波形（0〜1）
  String? _error;
  var _sent = false; // 「止めて日報にする」を押したか

  late final int _max = widget.appendTo?.secondsLeft ?? ref.read(settingsProvider).recordSeconds;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (!await _recorder.hasPermission()) {
      setState(() => _error = 'マイクの使用が許可されていません。\n設定アプリの「話すだけ日報」から、マイクをオンにしてください。');
      return;
    }
    final path = '${(await getTemporaryDirectory()).path}/nippo-${DateTime.now().millisecondsSinceEpoch}.m4a';
    try {
      await _recorder
          .start(const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1), path: path)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      if (mounted) setState(() => _error = '録音を始められませんでした。\nほかのアプリがマイクを使っていないか確かめて、もう一度お試しください。');
      return;
    }
    _amp = _recorder.onAmplitudeChanged(const Duration(milliseconds: 120)).listen((a) {
      if (_paused) return;
      // -60dB 以下を 0、0dB を 1 として棒の高さにする
      setState(() => _levels
        ..removeAt(0)
        ..add(((a.current + 60) / 60).clamp(0.05, 1.0)));
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_paused) return;
      setState(() => _seconds++);
      if (_seconds >= _max) _finish();
    });
  }

  Future<String?> _stop() async {
    _timer?.cancel();
    await _amp?.cancel();
    return _recorder.stop();
  }

  Future<void> _finish() async {
    if (_sent) return;
    _sent = true;
    final path = await _stop();
    if (!mounted || path == null) return;
    await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => ProcessingScreen(audio: File(path), seconds: _seconds, appendTo: widget.appendTo),
    ));
  }

  /// 「やめる」：1回だけ確かめる。録音は送らず、回数も減らさない
  Future<void> _quit() async {
    if (_error == null) {
      setState(() => _paused = true);
      await _recorder.pause();
      if (!mounted) return;
      final quit = await showModalBottomSheet<bool>(context: context, builder: (c) => QuitSheet(appending: widget.appendTo != null));
      if (!mounted) return;
      if (quit != true) {
        await _recorder.resume();
        setState(() => _paused = false);
        return;
      }
    }
    _leave();
  }

  void _leave() {
    final appendTo = widget.appendTo;
    if (appendTo != null) {
      // 付け足しをやめたら、元の日報の確認画面に戻る
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ReportScreen(saved: appendTo)));
    } else {
      ref.read(tabProvider.notifier).state = 0;
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _amp?.cancel();
    // 送らずに画面を閉じたときは、録った声を端末に残さない
    (_sent ? Future<void>.value() : _recorder.cancel()).whenComplete(_recorder.dispose);
    super.dispose();
  }

  String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final left = (_max - _seconds).clamp(0, _max);
    final quitLabel = widget.appendTo != null ? 'やめる（付け足さない）' : 'やめる（保存しない）';
    return PopScope(
      canPop: false, // 戻るの操作でも、うっかり消えないように確認を出す
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _quit();
      },
      child: Scaffold(
        backgroundColor: AppColors.night,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
            child: _error != null
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(_error!, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.7)),
                    const Spacer(),
                    _outlined('戻る', _leave),
                  ])
                : Column(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Dot(Color(0xFFFF8A73)),
                        const SizedBox(width: 8),
                        Text(_paused ? '一時停止中' : '録音中', style: const TextStyle(color: Color(0xFFFFD9D0), fontSize: 16, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                    const SizedBox(height: 20),
                    Semantics(
                      label: '経過 ${_seconds ~/ 60}分${_seconds % 60}秒',
                      child: ExcludeSemantics(child: Text(_mmss(_seconds), style: numberStyle(80, color: Colors.white).copyWith(height: 1))),
                    ),
                    const SizedBox(height: 10),
                    Text('あと$left秒話せます', style: const TextStyle(color: AppColors.nightSub, fontSize: 17)),
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _max == 0 ? 1 : _seconds / _max,
                        minHeight: 6,
                        color: AppColors.gold,
                        backgroundColor: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          for (final l in _levels)
                            Container(
                              width: 5,
                              height: 110 * l,
                              margin: const EdgeInsets.symmetric(horizontal: 2.5),
                              decoration: BoxDecoration(color: AppColors.wave, borderRadius: BorderRadius.circular(999)),
                            ),
                        ]),
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(18)),
                      child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('この順番で話すと、きれいにまとまります', style: TextStyle(color: AppColors.nightSub, fontSize: 16)),
                        SizedBox(height: 8),
                        Text('① やったこと\n② 売上と件数\n③ 明日の予定\n④ 気づいたこと', style: TextStyle(color: Colors.white, fontSize: 17, height: 1.7)),
                      ]),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _seconds == 0 || _paused ? null : _finish,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.gold,
                          foregroundColor: AppColors.text,
                          minimumSize: const Size.fromHeight(72),
                        ),
                        child: Text(widget.appendTo != null ? '止めて付け足す' : '止めて日報にする', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _outlined(quitLabel, _quit),
                  ]),
          ),
        ),
      ),
    );
  }

  Widget _outlined(String label, VoidCallback onPressed) => SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: AppColors.nightSub, width: 1.5),
            minimumSize: const Size.fromHeight(64),
          ),
          child: Text(label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ),
      );
}

/// 録音をやめるときの確認（下から出る）。true ならやめる
class QuitSheet extends StatelessWidget {
  const QuitSheet({super.key, this.appending = false});
  final bool appending;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('録音をやめますか？', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(appending ? 'ここまで話した内容は付け足されません。' : 'ここまで話した内容は保存されません。', style: const TextStyle(fontSize: 16, color: AppColors.sub)),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.pop(context, false),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
              child: const Text('録音を続ける', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, true),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, minimumSize: const Size.fromHeight(64)),
              child: Text(appending ? 'やめて日報に戻る' : 'やめてホームに戻る', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      );
}
