// App Store のスクリーンショット（6.9インチ）を架空のデータで撮る：
//   cd app && SHOT_DIR=../store/raw flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/store_screenshots_test.dart -d "iPhone 17 Pro Max"
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('App Store の画像', (tester) async {
    await launchApp(tester);
    await tester.tap(find.byType(Checkbox));
    await wait(tester, 500);
    await tester.tap(find.text('はじめる'));
    await tester.pumpAndSettle();
    await wait(tester, 800);
    await binding.takeScreenshot('5_guide');

    await tester.tap(find.text('スキップ'));
    await wait(tester, 1500);
    await binding.takeScreenshot('1_home');

    await tester.tap(find.bySemanticsLabel('押して話す。録音をはじめる'));
    await wait(tester, 4500);
    await binding.takeScreenshot('2_recording');

    await tester.tap(find.text('止めて日報にする'));
    await wait(tester, 7000);
    await tester.scrollUntilVisible(find.text('できあがりを見る'), 200);
    await tester.tap(find.text('できあがりを見る'));
    await wait(tester, 1200);
    await binding.takeScreenshot('3_report');

    await tester.tap(find.text('この内容で保存する'));
    await wait(tester, 1200);
    await tester.tap(find.text('ホームに戻る'));
    await wait(tester, 1500);
    await tester.tap(find.text('日報一覧'));
    await wait(tester, 800);
    await binding.takeScreenshot('4_list');
  });
}
