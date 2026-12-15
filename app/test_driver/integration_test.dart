// flutter drive で撮影用のテストを動かし、撮った画像を docs/images/ に保存する
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() => integrationDriver(onScreenshot: (name, bytes, [args]) async {
      File('../docs/images/$name.png').writeAsBytesSync(bytes);
      return true;
    });
