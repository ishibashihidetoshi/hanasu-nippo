import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'record_screen.dart';
import 'report_edit_screen.dart';

class ReportListScreen extends ConsumerWidget {
  const ReportListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(reportsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('日報'), actions: [
        IconButton(tooltip: 'ログアウト', icon: const Icon(Icons.logout), onPressed: () => FirebaseAuth.instance.signOut()),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecordScreen())),
        icon: const Icon(Icons.mic),
        label: const Text('今日の日報を話す'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(reportsProvider.future),
        child: reports.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('読み込めませんでした：$e'))]),
          data: (items) => items.isEmpty
              ? ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('まだ日報はありません。下のボタンから話してみましょう'))])
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final r = items[i].report;
                    return ListTile(
                      title: Text(r.date),
                      subtitle: Text(r.done.join('、'), maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: r.amountYen == null ? null : Text('¥${r.amountYen}'),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => ReportEditScreen(reportId: items[i].id, report: r),
                      )),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
