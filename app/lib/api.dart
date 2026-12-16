import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'models.dart';

const apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'https://zl72kh6o21.execute-api.ap-northeast-1.amazonaws.com',
);

class ApiException implements Exception {
  ApiException(this.status, this.message);
  /// 本人の1日の上限。全体の締め切り（「本日の受付は終了しました…」）はサーバーの言葉をそのまま出す
  bool get isDailyLimit => status == 429 && message == '今日の上限に達しました';
  final int status;
  final String message;
  @override
  String toString() => message;
}

/// API との通信をここに集める。テストではこのクラスごと偽物に差し替える。
class ApiClient {
  ApiClient(this._idToken, {Future<String?> Function()? appCheckToken, http.Client? client})
      : _appCheckToken = appCheckToken,
        _http = client ?? http.Client();

  /// Firebase の IDトークンを返す関数。期限が近ければ Firebase が自動で更新する。
  final Future<String> Function() _idToken;

  /// App Check のトークンを返す関数。取れないときは付けずに送る（サーバーが「ログだけ」なら通る）
  final Future<String?> Function()? _appCheckToken;
  final http.Client _http;

  Future<String?> _appCheck() async {
    try {
      return await _appCheckToken?.call();
    } catch (_) {
      return null;
    }
  }

  Future<dynamic> _send(String method, String path, [Object? body]) async {
    final req = http.Request(method, Uri.parse('$apiUrl$path'))
      ..headers['Authorization'] = 'Bearer ${await _idToken()}'
      ..headers['Content-Type'] = 'application/json';
    final appCheck = await _appCheck();
    if (appCheck != null) req.headers['X-Firebase-AppCheck'] = appCheck;
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(await _http.send(req));
    final data = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, (data is Map ? data['detail'] : null)?.toString() ?? '通信エラー（${res.statusCode}）');
    }
    return data;
  }

  /// 録音ファイルを S3 に直接アップロードし、その場所（audio_key）を返す。
  /// サーバーが署名したフォームで送る（大きさの上限はフォームに入っていて、S3 が確かめる）。
  Future<String> uploadAudio(File file) async {
    final up = await _send('POST', '/uploads') as Map<String, dynamic>;
    final req = http.MultipartRequest('POST', Uri.parse(up['upload_url'] as String))
      ..fields.addAll(Map<String, String>.from(up['fields'] as Map))
      ..files.add(await http.MultipartFile.fromPath('file', file.path)); // file は最後に置く（S3 の決まり）
    final res = await _http.send(req);
    if (res.statusCode >= 300) throw ApiException(res.statusCode, '音声を送れませんでした');
    return up['audio_key'] as String;
  }

  /// 文字起こしを始め、受付番号を返す。
  Future<String> startTranscription(String audioKey) async =>
      (await _send('POST', '/transcriptions', {'audio_key': audioKey}) as Map)['report_id'] as String;

  /// 同じ日報に話を付け足す（1回に数える）。終わるまで日報は「処理中」になる
  Future<void> appendAudio(String reportId, String audioKey, int seconds) =>
      _send('POST', '/reports/$reportId/append', {'audio_key': audioKey, 'seconds': seconds});

  Future<SavedReport> getTranscription(String reportId) async =>
      SavedReport.fromJson(await _send('GET', '/transcriptions/$reportId') as Map<String, dynamic>);

  Future<List<SavedReport>> listReports() async =>
      [for (final j in await _send('GET', '/reports') as List) SavedReport.fromJson(j as Map<String, dynamic>)];

  Future<void> updateReport(String reportId, Report report) => _send('PUT', '/reports/$reportId', report.toEditJson());

  Future<void> deleteReport(String reportId) => _send('DELETE', '/reports/$reportId');

  Future<void> setPush(String token, {required bool enabled}) => _send('PUT', '/me/push', {'token': token, 'enabled': enabled});

  Future<Usage> getUsage() async => Usage.fromJson(await _send('GET', '/usage') as Map<String, dynamic>);

  /// 本人の日報・音声・文字起こしをすべて消す
  Future<void> deleteMyData() => _send('DELETE', '/me');
}
