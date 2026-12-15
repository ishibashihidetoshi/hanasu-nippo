// デモ動画の流れ（_hanasu-nippo_docs/デモ動画_台本.md）を自動で操作する。録画は record_demo.sh が行う。
// 「DEMO:〜」の行を合図に、録画の開始・通知・録画の終了をする。
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive; // 動画が滑らかになるように

  testWidgets('デモ動画', (tester) async {
    await launchApp(tester, aiCount: 2); // AI が件数を「2件」と聞き間違えた日報を、その場で直す
    // 最後の通知を画面に出すため（シミュレータで初回だけ許可を聞かれる）。日報の処理は偽物のまま
    debugPrint('DEMO:PERMISSION');
    await FirebaseMessaging.instance.requestPermission();
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(alert: true, sound: true);
    debugPrint('DEMO:START');
    await wait(tester, 2000);

    // 1. はじめる
    await tester.tap(find.byType(Checkbox));
    await wait(tester, 1200);
    await tester.tap(find.text('はじめる'));
    await wait(tester, 2500);

    // 2. 始め方ガイド
    await tester.tap(find.text('次へ'));
    await wait(tester, 3000);
    await tester.tap(find.text('さっそく話してみる'));

    // 3. 録音中
    await wait(tester, 16000);
    await tester.tap(find.text('止めて日報にする'));

    // 4. 処理中
    await wait(tester, 7000);
    await tester.scrollUntilVisible(find.text('できあがりを見る'), 200);
    await wait(tester, 800);
    await tester.tap(find.text('できあがりを見る'));
    await wait(tester, 4500);

    // 5. 日報の確認と修正：件数を直し、メモを書いて保存
    await tester.scrollUntilVisible(find.bySemanticsLabel('売上（件数）を直す'), 200);
    await tester.tap(find.bySemanticsLabel('売上（件数）を直す'));
    await wait(tester, 1000);
    await tester.enterText(find.widgetWithText(TextField, '件数'), '3');
    await wait(tester, 1200);
    await tester.tap(find.text('決定'));
    await wait(tester, 1500);
    final memo = find.widgetWithText(TextField, '例：駐車場の白線が消えかけている');
    await tester.scrollUntilVisible(memo, 300);
    await wait(tester, 800);
    await tester.enterText(memo, '傘立てを入口に出す');
    await wait(tester, 1500);
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(tester, 1000);
    await tester.tap(find.text('この内容で保存する'));
    await wait(tester, 2500);

    // 6. 保存完了（「LINE・メールで送る」は共有の画面が開くので押さない）
    await wait(tester, 2500);

    // 7. ホームに戻って、日報一覧
    await tester.tap(find.text('ホームに戻る'));
    await wait(tester, 1500);
    await tester.tap(find.text('日報一覧'));
    await wait(tester, 5000);

    // 8. 通知（日報の中身は出さない）
    debugPrint('DEMO:PUSH');
    await wait(tester, 7000);
    debugPrint('DEMO:END');
    await wait(tester, 1500);
  });
}
