import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'models.dart';
import 'theme.dart';

/// 金額が話に出なかったときは「売上の記録なし」。¥0 とは区別する
String salesText(Report r) =>
    [r.amountYen == null ? '売上の記録なし' : yen(r.amountYen!), if (r.count != null) '${r.count}件'].join('／');

/// コピーや共有に使う全文
String reportText(Report r) {
  String list(List<Object> items) => items.isEmpty ? '（なし）' : items.map((e) => '・$e').join('\n');
  return [
    '${jpDate(r.date)}の日報：${r.title}',
    '',
    '【今日やったこと】\n${list(r.done)}',
    '【売上】\n${salesText(r)}',
    '【次の予定】\n${list(r.nextPlans)}',
    '【気づき・課題】\n${list(r.insights)}',
    if (r.memo.isNotEmpty) '【メモ】\n${r.memo}',
  ].join('\n');
}

/// Excel でそのまま開けるよう、先頭に BOM を付けた CSV
String reportsCsv(List<Report> reports) {
  String cell(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
  final rows = [
    ['日付', 'タイトル', '今日やったこと', '売上（円）', '件数', '次の予定', '気づき・課題', 'メモ'],
    for (final r in reports)
      [r.date, r.title, r.done.join('\n'), r.amountYen, r.count, r.nextPlans.join('\n'), r.insights.join('\n'), r.memo],
  ];
  return '﻿${rows.map((row) => row.map(cell).join(',')).join('\r\n')}\r\n';
}

Future<Uint8List> reportsPdf(List<Report> reports) async {
  // 日本語を出すため、アプリに同梱した本文の書体を PDF にも埋め込む
  final font = pw.Font.ttf(await rootBundle.load('assets/fonts/ZenKakuGothicNew-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/ZenKakuGothicNew-Bold.ttf'));
  final doc = pw.Document(theme: pw.ThemeData.withFont(base: font, bold: bold));
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    build: (_) => [
      for (final r in reports) ...[
        pw.Header(level: 1, text: '${jpDate(r.date)}　${r.title}'),
        pw.Text(reportText(r).split('\n').skip(2).join('\n'), style: const pw.TextStyle(lineSpacing: 4)),
        pw.SizedBox(height: 16),
      ],
    ],
  ));
  return doc.save();
}

Future<void> sharePdf(List<Report> reports, String name) async =>
    Printing.sharePdf(bytes: await reportsPdf(reports), filename: '$name.pdf');

Future<void> shareTextFile(String text, String fileName, {String mime = 'text/plain'}) async {
  final file = File('${(await getTemporaryDirectory()).path}/$fileName');
  await file.writeAsString(text);
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mime)]));
}

/// OS の共有シート（LINE などもここから）
Future<void> shareText(String text) => SharePlus.instance.share(ShareParams(text: text));
