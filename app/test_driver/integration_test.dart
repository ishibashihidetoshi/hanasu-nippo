// flutter drive で撮影用のテストを動かし、撮った画像を保存する（既定は docs/images/。SHOT_DIR で変えられる）
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() {
  final dir = Platform.environment['SHOT_DIR'] ?? '../docs/images';
  Directory(dir).createSync(recursive: true);
  return integrationDriver(onScreenshot: (name, bytes, [args]) async {
    File('$dir/$name.png').writeAsBytesSync(bytes);
    return true;
  });
}
