// 下のタブを行き来しても固まらないこと（実機で「設定 → 話す」で止まった報告を受けて）
//   cd app && flutter test integration_test/tabs_test.dart -d <シミュレータ>
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('設定タブと話すタブを何回行き来しても、ホームが動き、録音を始められる', (tester) async {
    await launchApp(tester, signedIn: true);
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('設定').last); // 下のタブ（設定画面の見出しより後ろにある）
      await wait(tester, 400);
      expect(find.text('録音の長さ'), findsOneWidget);
      await tester.tap(find.text('話す'));
      await wait(tester, 400);
      expect(find.text('押して話す'), findsOneWidget);
      await tester.tap(find.text('日報一覧'));
      await wait(tester, 400);
      expect(find.text('今月の売上'), findsOneWidget);
    }
    await tester.tap(find.text('話す'));
    await wait(tester, 400);
    await tester.tap(find.bySemanticsLabel('押して話す。録音をはじめる'));
    await wait(tester, 1500);
    expect(find.text('止めて日報にする'), findsOneWidget);
  });
}
