// API に App Check のトークンを付けて送ること（取れないときも送るのはやめない）
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanasu_nippo/api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Future<http.BaseRequest> send(Future<String?> Function()? appCheck) async {
    late http.BaseRequest seen;
    final api = ApiClient(
      () async => 'id-token',
      appCheckToken: appCheck,
      client: MockClient((req) async {
        seen = req;
        return http.Response(jsonEncode({'used': 0, 'limit': 10}), 200);
      }),
    );
    await api.getUsage();
    return seen;
  }

  test('App Check のトークンがあればヘッダーに付ける', () async {
    final req = await send(() async => 'app-check-token');
    expect(req.headers['X-Firebase-AppCheck'], 'app-check-token');
    expect(req.headers['Authorization'], 'Bearer id-token');
  });

  test('App Check のトークンが取れなくても、付けずに送る', () async {
    expect((await send(() async => throw Exception('attest failed'))).headers.containsKey('X-Firebase-AppCheck'), isFalse);
    expect((await send(null)).headers.containsKey('X-Firebase-AppCheck'), isFalse);
  });

  test('全体の締め切りは、本人の上限とは別の言葉で出す', () {
    expect(ApiException(429, '今日の上限に達しました').isDailyLimit, isTrue);
    expect(ApiException(429, '本日の受付は終了しました。明日またお試しください').isDailyLimit, isFalse);
  });
}
