/// API とやりとりする日報の形。API 側の Pydantic スキーマ（api/app/schemas.py）と同じ項目。
class NextPlan {
  const NextPlan({this.when, required this.content});
  final String? when;
  final String content;

  factory NextPlan.fromJson(Map<String, dynamic> j) =>
      NextPlan(when: j['when'] as String?, content: j['content'] as String);
  Map<String, dynamic> toJson() => {'when': when, 'content': content};
}

class Report {
  const Report({
    required this.date,
    required this.done,
    this.amountYen,
    this.count,
    required this.nextPlans,
    required this.insights,
  });

  final String date;
  final List<String> done;
  final int? amountYen; // null は「話に出なかった」。0円とは区別する
  final int? count;
  final List<NextPlan> nextPlans;
  final List<String> insights;

  factory Report.fromJson(Map<String, dynamic> j) {
    final sales = j['sales'] as Map<String, dynamic>;
    return Report(
      date: j['date'] as String,
      done: List<String>.from(j['done'] as List),
      amountYen: sales['amount_yen'] as int?,
      count: sales['count'] as int?,
      nextPlans: [for (final p in j['next_plans'] as List) NextPlan.fromJson(p as Map<String, dynamic>)],
      insights: List<String>.from(j['insights'] as List),
    );
  }

  /// PUT /reports/{id} に送る本文（日付はサーバーが持っているので送らない）
  Map<String, dynamic> toBodyJson() => {
        'done': done,
        'sales': {'amount_yen': amountYen, 'count': count},
        'next_plans': [for (final p in nextPlans) p.toJson()],
        'insights': insights,
      };
}

class SavedReport {
  const SavedReport({required this.id, required this.createdAt, required this.report});
  final String id;
  final String createdAt;
  final Report report;

  factory SavedReport.fromJson(Map<String, dynamic> j) => SavedReport(
        id: j['report_id'] as String,
        createdAt: j['created_at'] as String,
        report: Report.fromJson(j['report'] as Map<String, dynamic>),
      );
}
