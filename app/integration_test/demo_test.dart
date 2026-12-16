// デモ動画の流れ（_hanasu-nippo_docs/デモ動画_台本.md）を自動で操作する。録画は record_demo.sh が行う。
// 「DEMO:〜」の行を合図に、録画の開始・通知・録画の終了をする。
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support.dart';

/// 画面の縦のスクロール（横に流れる部品があっても迷わないように）
final _vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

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
    debugPrint('DEMO:SCENE 1');
    await tester.tap(find.byType(Checkbox));
    await wait(tester, 1200);
    await tester.tap(find.text('はじめる'));
    await wait(tester, 2500);

    // 2. 始め方ガイド
    debugPrint('DEMO:SCENE 2');
    await tester.tap(find.text('次へ'));
    await wait(tester, 3000);
    await tester.tap(find.text('さっそく話してみる'));

    // 3. 録音中：経過時間と「この順番で話すと…」
    debugPrint('DEMO:SCENE 3');
    await wait(tester, 9000);
    await tester.tap(find.text('止めて日報にする'));

    // 4. 処理中：受付番号と進み具合
    debugPrint('DEMO:SCENE 4');
    await wait(tester, 6500);
    await tester.scrollUntilVisible(find.text('できあがりを見る'), 200, scrollable: _vertical);
    await wait(tester, 600);
    await tester.tap(find.text('できあがりを見る'));
    await wait(tester, 3000);

    // 5. 確認・修正：件数を直す → 話した内容を開いて閉じる
    debugPrint('DEMO:SCENE 5');
    await tester.scrollUntilVisible(find.bySemanticsLabel('売上（件数）を直す'), 200, scrollable: _vertical);
    await wait(tester, 800);
    await tester.tap(find.bySemanticsLabel('売上（件数）を直す'));
    await wait(tester, 1000);
    await tester.enterText(find.widgetWithText(TextField, '件数'), '3');
    await wait(tester, 1200);
    await tester.tap(find.text('決定'));
    await wait(tester, 1500);
    await tester.scrollUntilVisible(find.text('話した内容を見る'), 300, scrollable: _vertical);
    await wait(tester, 600);
    await tester.tap(find.text('話した内容を見る'));
    await wait(tester, 2500);
    await tester.tap(find.text('話した内容を閉じる'));
    await wait(tester, 1200);

    // 6. 続けて話す：言い忘れを付け足す
    debugPrint('DEMO:SCENE 6');
    await tester.tap(find.text('続けて話す（付け足す）'));
    await wait(tester, 1800);
    await tester.tap(find.text('上書きして続ける')); // 直した件数も、話し直した内容から作り直される
    await wait(tester, 5500);
    await tester.tap(find.text('止めて付け足す'));
    await wait(tester, 6500);
    await tester.scrollUntilVisible(find.text('できあがりを見る'), 200, scrollable: _vertical);
    await tester.tap(find.text('できあがりを見る'));
    await wait(tester, 2000);
    final added = find.textContaining('傘立てがあると');
    await tester.scrollUntilVisible(added, 250, scrollable: _vertical);
    await wait(tester, 3000);

    // 7. 保存 → 保存完了
    debugPrint('DEMO:SCENE 7');
    await tester.tap(find.text('この内容で保存する'));
    await wait(tester, 3000);

    // 8. LINE・メールで送る：共有シートを一瞬見せる（閉じるのは record_demo.sh を見ている人。待った分は動画から切る）
    debugPrint('DEMO:SCENE 8');
    await tester.tap(find.text('LINE・メールで送る'));
    await wait(tester, 2500);
    debugPrint('DEMO:SHARE');
    await wait(tester, 45000);
    debugPrint('DEMO:SHARE_END');
    await wait(tester, 1000);
    await tester.tap(find.text('ホームに戻る'));

    // 9. ホーム：金色の波紋
    debugPrint('DEMO:SCENE 9');
    await wait(tester, 3500);

    // 10. 日報一覧：今月の売上と週の区切り
    debugPrint('DEMO:SCENE 10');
    await tester.tap(find.text('日報一覧'));
    await wait(tester, 4500);

    // 11. 通知（日報の中身は出さない）
    debugPrint('DEMO:SCENE 11');
    debugPrint('DEMO:PUSH');
    await wait(tester, 6000);
    debugPrint('DEMO:END');
    await wait(tester, 1500);
  });
}
