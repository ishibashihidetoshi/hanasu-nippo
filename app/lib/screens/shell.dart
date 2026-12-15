import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../push.dart';
import '../theme.dart';

import 'home_screen.dart';
import 'recording_screen.dart';
import 'report_list_screen.dart';
import 'settings_screen.dart';

/// 下のタブ「話す / 日報一覧 / 設定」
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    // 通知を押して開いたら「日報一覧」タブへ
    void openList(RemoteMessage? m) {
      if (m != null) ref.read(tabProvider.notifier).state = 1;
      ref.invalidate(reportsProvider);
    }

    FirebaseMessaging.instance.getInitialMessage().then(openList);
    _subs.add(FirebaseMessaging.onMessageOpenedApp.listen(openList));
    _subs.add(FirebaseMessaging.onMessage.listen((_) => ref.invalidate(reportsProvider))); // 開いている間に届いたら一覧を更新
    // 宛先（トークン）が変わったら登録し直す
    _subs.add(PushNotice.tokenRefresh.listen((t) {
      if (ref.read(settingsProvider).notifyDone == true) ref.read(apiProvider).setPush(t, enabled: true).ignore();
    }));
    // 始め方ガイドの「さっそく話してみる」から来たら、録音画面を開く
    if (ref.read(openRecorderProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(openRecorderProvider.notifier).state = false;
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecordingScreen()));
      });
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(tabProvider);
    return Scaffold(
      body: IndexedStack(index: index, children: const [HomeScreen(), ReportListScreen(), SettingsScreen()]),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [BoxShadow(color: AppColors.line, offset: Offset(0, -1))],
        ),
        child: SafeArea(
          child: Row(children: [
            for (final (i, icon, label) in [(0, Icons.mic_none_rounded, '話す'), (1, Icons.article_outlined, '日報一覧'), (2, Icons.settings_outlined, '設定')])
              Expanded(
                child: Semantics(
                  selected: index == i,
                  child: InkWell(
                    onTap: () => ref.read(tabProvider.notifier).state = i,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(icon, size: 26, color: index == i ? AppColors.ai : AppColors.memo),
                        const SizedBox(height: 4),
                        // 選ばれているタブは色に加えて太字でも示す
                        Text(label,
                            style: TextStyle(
                                fontSize: 14,
                                color: index == i ? AppColors.ai : AppColors.memo,
                                fontWeight: index == i ? FontWeight.w700 : FontWeight.w400)),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
