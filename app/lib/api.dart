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
  final int status;
  final String message;
  @override
  String toString() => message;
}

/// API との通信をここに集める。テストではこのクラスごと偽物に差し替える。
class ApiClient {
  ApiClient(this._idToken, {http.Client? client}) : _http = client ?? http.Client();

  /// Firebase の IDトークンを返す関数。期限が近ければ Firebase が自動で更新する。
  final Future<String> Function() _idToken;
  final http.Client _http;

  Future<dynamic> _send(String method, String path, [Object? body]) async {
    final req = http.Request(method, Uri.parse('$apiUrl$path'))
      ..headers['Authorization'] = 'Bearer ${await _idToken()}'
      ..headers['Content-Type'] = 'application/json';
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(await _http.send(req));
    final data = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, (data is Map ? data['detail'] : null)?.toString() ?? 'エラー ${res.statusCode}');
    }
    return data;
  }

  /// 録音ファイルを S3 に直接アップロードし、その場所（audio_key）を返す。
  Future<String> uploadAudio(File file) async {
    final up = await _send('POST', '/uploads') as Map<String, dynamic>;
    final res = await _http.put(
      Uri.parse(up['upload_url'] as String),
      headers: {'Content-Type': 'audio/mp4'},
      body: await file.readAsBytes(),
    );
    if (res.statusCode != 200) throw ApiException(res.statusCode, '音声のアップロードに失敗しました');
    return up['audio_key'] as String;
  }

  Future<String> startTranscription(String audioKey) async =>
      (await _send('POST', '/transcriptions', {'audio_key': audioKey}) as Map)['report_id'] as String;

  /// 完了していれば日報、まだなら null。
  Future<Report?> getTranscription(String reportId) async {
    final j = await _send('GET', '/transcriptions/$reportId') as Map<String, dynamic>;
    return j['report'] == null ? null : Report.fromJson(j['report'] as Map<String, dynamic>);
  }

  Future<List<SavedReport>> listReports() async =>
      [for (final j in await _send('GET', '/reports') as List) SavedReport.fromJson(j as Map<String, dynamic>)];

  Future<void> updateReport(String reportId, Report report) => _send('PUT', '/reports/$reportId', report.toBodyJson());
}
