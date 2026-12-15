// README のスクリーンショットを撮る：
//   cd app && flutter drive --driver=test_driver/integration_test.dart --target=integration_test/screenshots_test.dart -d <シミュレータ>
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('README の画像', (tester) async {
    await launchApp(tester);
    await tester.tap(find.byType(Checkbox));
    await wait(tester, 500);

    await tester.tap(find.text('はじめる'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('スキップ'));
    await wait(tester, 4500); // 録音画面：4秒たったところ
    await binding.takeScreenshot('recording');

    await tester.tap(find.text('止めて日報にする'));
    await wait(tester, 7000); // 処理中 → できあがり
    await tester.scrollUntilVisible(find.text('できあがりを見る'), 200);
    await tester.tap(find.text('できあがりを見る'));
    await wait(tester, 1200); // 画面の切り替えが終わるまで
    await binding.takeScreenshot('report');

    await tester.tap(find.text('この内容で保存する'));
    await wait(tester, 1200);
    await tester.tap(find.text('ホームに戻る'));
    await wait(tester, 1500);
    await binding.takeScreenshot('home');
    await tester.tap(find.text('日報'));
    await wait(tester, 800);
    await binding.takeScreenshot('list');
  });
}
