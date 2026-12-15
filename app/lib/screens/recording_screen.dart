import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../providers.dart';
import '../theme.dart';
import 'processing_screen.dart';

/// 3. 録音中：開いたらすぐ録音を始める。設定の長さで自動的に止まる。
class RecordingScreen extends ConsumerStatefulWidget {
  const RecordingScreen({super.key});

  @override
  ConsumerState<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends ConsumerState<RecordingScreen> {
  late final _recorder = ref.read(recorderProvider)();
  Timer? _timer;
  StreamSubscription<Amplitude>? _amp;
  var _seconds = 0;
  final _levels = List<double>.filled(28, 0.05, growable: true); // 波形（0〜1）
  String? _error;
  var _sent = false; // 「止めて日報にする」を押したか

  late final int _max = ref.read(settingsProvider).recordSeconds;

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
      // -60dB 以下を 0、0dB を 1 として棒の高さにする
      setState(() => _levels
        ..removeAt(0)
        ..add(((a.current + 60) / 60).clamp(0.05, 1.0)));
    });
    setState(() => _seconds = 0);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _seconds = t.tick);
      if (t.tick >= _max) _finish();
    });
  }

  Future<String?> _stop() async {
    _timer?.cancel();
    await _amp?.cancel();
    return _recorder.stop();
  }

  Future<void> _finish() async {
    _sent = true;
    final path = await _stop();
    if (!mounted || path == null) return;
    await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ProcessingScreen(audio: File(path), seconds: _seconds)));
  }

  Future<void> _retry() async {
    _timer?.cancel();
    await _amp?.cancel();
    await _recorder.cancel(); // 止めて、録った音声ファイルも消す
    await _start();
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
    return Scaffold(
      backgroundColor: AppColors.night,
      appBar: AppBar(
        backgroundColor: AppColors.night,
        foregroundColor: Colors.white,
        leading: IconButton(tooltip: '録音をやめて戻る', icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop()),
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
          child: _error != null
              ? Text(_error!, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.7))
              : Column(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Dot(Color(0xFFFF8A73)),
                      SizedBox(width: 8),
                      Text('録音中', style: TextStyle(color: Color(0xFFFFD9D0), fontSize: 14, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                  const SizedBox(height: 28),
                  Semantics(
                    label: '経過 ${_seconds ~/ 60}分${_seconds % 60}秒',
                    child: ExcludeSemantics(child: Text(_mmss(_seconds), style: numberStyle(80, color: Colors.white).copyWith(height: 1))),
                  ),
                  const SizedBox(height: 10),
                  Text('残り $left秒', style: const TextStyle(color: AppColors.nightSub, fontSize: 14)),
                  const SizedBox(height: 20),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: _seconds / _max,
                      minHeight: 6,
                      color: AppColors.gold,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  const SizedBox(height: 28),
                  ExcludeSemantics(
                    child: SizedBox(
                      height: 140,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        for (final l in _levels)
                          Container(
                            width: 5,
                            height: 140 * l,
                            margin: const EdgeInsets.symmetric(horizontal: 2.5),
                            decoration: BoxDecoration(color: AppColors.wave, borderRadius: BorderRadius.circular(999)),
                          ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(18)),
                    child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('話しやすい順番', style: TextStyle(color: AppColors.nightSub, fontSize: 12)),
                      SizedBox(height: 8),
                      Text('今日やったこと → 売上と件数 → 明日の予定 → 気づき', style: TextStyle(color: Colors.white, fontSize: 14, height: 1.7)),
                    ]),
                  ),
                  const Spacer(),
                  Semantics(
                    button: true,
                    label: '録音を止めて日報にする',
                    child: GestureDetector(
                      onTap: _seconds == 0 ? null : _finish,
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: 0.12), spreadRadius: 10)],
                        ),
                        child: Center(
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const ExcludeSemantics(child: Text('止めて日報にする', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700))),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _retry,
                    child: const Text('やり直す',
                        style: TextStyle(color: AppColors.paleAi, fontSize: 14, decoration: TextDecoration.underline, decorationColor: AppColors.paleAi)),
                  ),
                ]),
        ),
      ),
    );
  }
}
