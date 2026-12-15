/// API とやりとりする日報の形。API 側の Pydantic スキーマ（api/app/schemas.py）と同じ項目。
class NextPlan {
  const NextPlan({this.when, required this.content});
  final String? when;
  final String content;

  factory NextPlan.fromJson(Map<String, dynamic> j) => NextPlan(when: j['when'] as String?, content: j['content'] as String);
  Map<String, dynamic> toJson() => {'when': when, 'content': content};
  @override
  String toString() => when == null ? content : '$when $content';
}

/// 文字起こしの聞き間違いを、AI が文脈から直した箇所
class Correction {
  const Correction(this.heard, this.corrected);
  final String heard;
  final String corrected;

  factory Correction.fromJson(Map<String, dynamic> j) => Correction(j['heard'] as String, j['corrected'] as String);
  Map<String, dynamic> toJson() => {'heard': heard, 'corrected': corrected};
}

class Report {
  const Report({
    required this.date,
    required this.title,
    required this.done,
    this.amountYen,
    this.count,
    required this.nextPlans,
    required this.insights,
    this.corrections = const [],
    this.memo = '',
  });

  final String date;
  final String title; // AI が提案し、本人が直せる
  final List<String> done;
  final int? amountYen; // null は「売上の記録なし」。0円とは区別する
  final int? count;
  final List<NextPlan> nextPlans;
  final List<String> insights;
  final List<Correction> corrections;
  final String memo; // 本人だけが書く。AI は触らない

  factory Report.fromJson(Map<String, dynamic> j) {
    final sales = j['sales'] as Map<String, dynamic>;
    return Report(
      date: j['date'] as String,
      title: j['title'] as String,
      done: List<String>.from(j['done'] as List),
      amountYen: sales['amount_yen'] as int?,
      count: sales['count'] as int?,
      nextPlans: [for (final p in j['next_plans'] as List) NextPlan.fromJson(p as Map<String, dynamic>)],
      insights: List<String>.from(j['insights'] as List),
      corrections: [for (final c in (j['corrections'] as List? ?? [])) Correction.fromJson(c as Map<String, dynamic>)],
      memo: j['memo'] as String? ?? '',
    );
  }

  Report copyWith({
    String? title,
    List<String>? done,
    int? Function()? amountYen,
    int? Function()? count,
    List<NextPlan>? nextPlans,
    List<String>? insights,
    String? memo,
  }) =>
      Report(
        date: date,
        title: title ?? this.title,
        done: done ?? this.done,
        amountYen: amountYen != null ? amountYen() : this.amountYen,
        count: count != null ? count() : this.count,
        nextPlans: nextPlans ?? this.nextPlans,
        insights: insights ?? this.insights,
        corrections: corrections,
        memo: memo ?? this.memo,
      );

  /// PUT /reports/{id} に送る本文（日付はサーバーが持っているので送らない）
  Map<String, dynamic> toEditJson() => {
        'title': title,
        'done': done,
        'sales': {'amount_yen': amountYen, 'count': count},
        'next_plans': [for (final p in nextPlans) p.toJson()],
        'insights': insights,
        'corrections': [for (final c in corrections) c.toJson()],
        'memo': memo,
      };
}

/// 処理の段階。IN_PROGRESS（文字起こし中）→ ORGANIZING（日報に整理中）→ COMPLETED / FAILED
enum JobStatus {
  inProgress,
  organizing,
  completed,
  failed;

  static JobStatus parse(String s) => switch (s) {
        'COMPLETED' => completed,
        'FAILED' => failed,
        'ORGANIZING' => organizing,
        _ => inProgress,
      };
}

class SavedReport {
  const SavedReport({required this.id, required this.createdAt, required this.status, this.report, this.transcript, this.error, this.seconds = 0});
  final String id; // 受付番号（Transcribe のジョブ名）
  final String createdAt;
  final JobStatus status;
  final Report? report; // 処理中・失敗のときは null
  final String? transcript;
  final String? error;
  final int seconds; // これまでに話した長さ（付け足しを含む）

  /// 1つの日報に話せる長さの合計（サーバーの MAX_TOTAL_SECONDS と同じ）
  static const maxTotalSeconds = 120;
  int get secondsLeft => (maxTotalSeconds - seconds).clamp(0, maxTotalSeconds);

  SavedReport withReport(Report r) =>
      SavedReport(id: id, createdAt: createdAt, status: status, report: r, transcript: transcript, seconds: seconds);

  /// 画面に出す短い受付番号（id の末尾から作る4桁。問い合わせのときの目印）
  String get receiptNo => receiptNoOf(id);

  factory SavedReport.fromJson(Map<String, dynamic> j) => SavedReport(
        id: j['report_id'] as String,
        createdAt: (j['created_at'] as String?) ?? '',
        status: JobStatus.parse(j['status'] as String),
        report: j['report'] == null ? null : Report.fromJson(j['report'] as Map<String, dynamic>),
        transcript: j['transcript'] as String?,
        error: j['error'] as String?,
        seconds: j['seconds'] as int? ?? 0,
      );
}

String receiptNoOf(String id) =>
    (int.parse(id.replaceAll(RegExp('[^0-9a-f]'), '').substring(24), radix: 16) % 10000).toString().padLeft(4, '0');

/// 今日あと何回日報を作れるか（費用を守るため、上限はサーバーが数える）
class Usage {
  const Usage({required this.used, required this.limit});
  final int used;
  final int limit;
  int get left => (limit - used).clamp(0, limit);
  factory Usage.fromJson(Map<String, dynamic> j) => Usage(used: j['used'] as int, limit: j['limit'] as int);
}
