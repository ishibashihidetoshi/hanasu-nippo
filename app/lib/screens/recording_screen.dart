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
  final _recorder = AudioRecorder();
  Timer? _timer;
  StreamSubscription<Amplitude>? _amp;
  var _seconds = 0;
  final _levels = List<double>.filled(32, 0.05, growable: true); // 波形（0〜1）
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
    await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ProcessingScreen(audio: File(path))));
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
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('録音中')),
        body: SafeArea(
          child: _error != null
              ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: AppColors.danger)))
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(children: [
                    const Spacer(),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                      _time('経過', _mmss(_seconds)),
                      _time('残り', _mmss((_max - _seconds).clamp(0, _max))),
                    ]),
                    const SizedBox(height: 32),
                    Semantics(
                      label: '録音中の音の大きさ',
                      child: SizedBox(
                        height: 80,
                        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                          for (final l in _levels)
                            Expanded(
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 2),
                                height: 80 * l,
                                decoration: BoxDecoration(color: AppColors.ai, borderRadius: BorderRadius.circular(3)),
                              ),
                            ),
                        ]),
                      ),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _seconds == 0 ? null : _finish,
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('止めて日報にする', style: TextStyle(fontSize: 18)),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.replay),
                      label: const Text('やり直す'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    ),
                  ]),
                ),
        ),
      );

  Widget _time(String label, String value) => Column(children: [
        Text(label, style: const TextStyle(color: AppColors.sub)),
        Text(value, style: numberStyle(44)),
      ]);
}
