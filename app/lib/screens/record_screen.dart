import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'report_edit_screen.dart';

class RecordScreen extends ConsumerWidget {
  const RecordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recordProvider);
    final controller = ref.read(recordProvider.notifier);

    // 日報ができたら修正画面へ
    ref.listen(recordProvider, (_, next) {
      if (next is Done) {
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
          builder: (_) => ReportEditScreen(reportId: next.reportId, report: next.report),
        ));
        controller.reset();
      }
    });

    return Scaffold(
      appBar: AppBar(title: const Text('今日の日報を話す')),
      body: Center(
        child: switch (state) {
          Idle() => _BigButton(icon: Icons.mic, label: '話しはじめる', onTap: controller.start),
          Recording(:final seconds) => Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${maxSeconds - seconds}', style: Theme.of(context).textTheme.displayLarge),
              const Text('残り秒数'),
              const SizedBox(height: 24),
              _BigButton(icon: Icons.stop, label: '話しおわった', onTap: controller.stop, color: Colors.red),
            ]),
          Processing(:final message) => Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(message),
            ]),
          Done() => const CircularProgressIndicator(),
          Failed(:final message) => Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                OutlinedButton(onPressed: controller.reset, child: const Text('もう一度')),
              ]),
            ),
        },
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({required this.icon, required this.label, required this.onTap, this.color});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox.square(
          dimension: 160,
          child: FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(shape: const CircleBorder(), backgroundColor: color),
            child: Icon(icon, size: 72, semanticLabel: label),
          ),
        ),
        const SizedBox(height: 12),
        Text(label),
      ]);
}
