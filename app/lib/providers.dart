import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'api.dart';
import 'models.dart';

/// ログイン中のユーザー（未ログインなら null）
final authProvider = StreamProvider<User?>((ref) => FirebaseAuth.instance.authStateChanges());

final apiProvider = Provider<ApiClient>(
  (ref) => ApiClient(() async => (await FirebaseAuth.instance.currentUser!.getIdToken())!),
);

/// 過去の日報の一覧。保存したら ref.invalidate して取り直す。
final reportsProvider = FutureProvider.autoDispose<List<SavedReport>>((ref) => ref.watch(apiProvider).listReports());

// ---- 録音 → アップロード → 文字起こし待ち の状態 ----

sealed class RecordState {
  const RecordState();
}

class Idle extends RecordState {
  const Idle();
}

class Recording extends RecordState {
  const Recording(this.seconds);
  final int seconds;
}

class Processing extends RecordState {
  const Processing(this.message);
  final String message;
}

class Done extends RecordState {
  const Done(this.reportId, this.report);
  final String reportId;
  final Report report;
}

class Failed extends RecordState {
  const Failed(this.message);
  final String message;
}

const maxSeconds = 60;
const pollInterval = Duration(seconds: 3);
const maxPolls = 60; // 3秒 × 60回 = 最大3分待つ

class RecordController extends Notifier<RecordState> {
  final _recorder = AudioRecorder();
  Timer? _timer;

  @override
  RecordState build() {
    ref.onDispose(() {
      _timer?.cancel();
      _recorder.dispose();
    });
    return const Idle();
  }

  Future<void> start() async {
    if (!await _recorder.hasPermission()) {
      state = const Failed('マイクの使用を許可してください（設定アプリから変更できます）');
      return;
    }
    final dir = await getTemporaryDirectory();
    await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: '${dir.path}/nippo.m4a');
    state = const Recording(0);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (t.tick >= maxSeconds) {
        stop();
      } else {
        state = Recording(t.tick);
      }
    });
  }

  Future<void> stop() async {
    _timer?.cancel();
    final path = await _recorder.stop();
    if (path == null) {
      state = const Failed('録音できませんでした');
      return;
    }
    await _process(File(path));
  }

  Future<void> _process(File audio) async {
    final api = ref.read(apiProvider);
    try {
      state = const Processing('音声を送っています');
      final reportId = await api.startTranscription(await api.uploadAudio(audio));
      state = const Processing('日報にまとめています');
      for (var i = 0; i < maxPolls; i++) {
        await Future<void>.delayed(pollInterval);
        final report = await api.getTranscription(reportId);
        if (report != null) {
          state = Done(reportId, report);
          return;
        }
      }
      state = const Failed('時間がかかりすぎています。もう一度お試しください');
    } catch (e) {
      state = Failed('うまくいきませんでした：$e');
    } finally {
      if (await audio.exists()) await audio.delete(); // 端末にも声を残さない
    }
  }

  void reset() => state = const Idle();
}

final recordProvider = NotifierProvider<RecordController, RecordState>(RecordController.new);
