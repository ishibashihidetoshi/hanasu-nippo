import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import 'recording_screen.dart';
import 'settings_screen.dart';

String isoDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 2. 話す（ホーム）
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const examples = [
    (AppColors.ai, '今日やったこと'),
    (AppColors.ok, '売上と件数'),
    (AppColors.caution, '明日の予定'),
    (AppColors.insight, '気づき・課題'),
  ];

  /// 昨日の日報の一言（例：¥18,000・2件／明日 10:00 予約あり）
  static String yesterdayLine(Report r) {
    final parts = <String>[
      r.amountYen == null ? '売上の記録なし' : '${yen(r.amountYen!)}${r.count == null ? '' : '・${r.count}件'}',
      if (r.nextPlans.isNotEmpty) '次：${r.nextPlans.first.when ?? ''} ${r.nextPlans.first.content}'.replaceAll('  ', ' '),
    ];
    return parts.join('／');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final yesterday = isoDate(now.subtract(const Duration(days: 1)));
    final reports = ref.watch(reportsProvider).valueOrNull ?? const <SavedReport>[];
    final y = reports.where((r) => r.report?.date == yesterday).firstOrNull?.report;
    final seconds = ref.watch(settingsProvider).recordSeconds;
    final usage = ref.watch(usageProvider).valueOrNull;
    final limited = usage != null && usage.left == 0;

    void start() {
      if (limited) return;
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecordingScreen()));
    }

    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${now.year}年 ${jpDate(isoDate(now))}', style: numberStyle(16, color: AppColors.sub)),
                const SizedBox(height: 4),
                const Text('お疲れさまでした', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
              ]),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.text, minimumSize: const Size(48, 48)),
              icon: const Icon(Icons.settings_outlined),
              label: const Text('設定', style: TextStyle(fontSize: 16)),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
            ),
          ]),
          const SizedBox(height: 20),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('こんなことを話してください', style: TextStyle(color: AppColors.sub, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.9,
                children: [
                  for (final (color, label) in examples)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: AppColors.iconBg, borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [Dot(color), const SizedBox(width: 8), Flexible(child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)))]),
                    ),
                ],
              ),
            ]),
          ),
          const SizedBox(height: 52),
          Center(
            child: Semantics(
              button: true,
              enabled: !limited,
              label: limited ? '今日の上限に達しました' : '押して話す。録音をはじめる',
              child: GestureDetector(
                onTap: start,
                child: Ripple(
                  active: !limited,
                  child: Container(
                    width: 200,
                    height: 200,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.paleAi,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.gold, width: 2),
                    ),
                    child: Container(
                      decoration: BoxDecoration(color: limited ? AppColors.memo : AppColors.ai, shape: BoxShape.circle),
                      child: Icon(limited ? Icons.mic_off_outlined : Icons.mic_none_rounded, size: 72, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 40),
          ExcludeSemantics(
            child: Center(
              child: Text(limited ? '今日の上限に達しました' : '押して話す', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              limited ? '日報は1日${usage.limit}回まで作れます。明日また話してください。' : '$seconds秒ほど話すだけ。あとから直せます。',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.sub, fontSize: 16),
            ),
          ),
          const SizedBox(height: 40),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            onTap: () => ref.read(tabProvider.notifier).state = 1,
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('昨日の日報', style: TextStyle(color: AppColors.sub, fontSize: 14)),
                  const SizedBox(height: 4),
                  Text(y == null ? '昨日の日報はありません' : yesterdayLine(y),
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ]),
              ),
              const Icon(Icons.chevron_right, color: AppColors.sub),
            ]),
          ),
        ]),
      ),
    );
  }
}


/// マイクの周りに、金の輪が水面の波紋のように外へ広がり続ける。「ここを押す」を動きで伝える。
/// 3本の輪を 1/3 周期（約0.93秒）ずつずらす。1本は2.8秒で 1倍→1.55倍、不透明度 0.85→0。
/// 端末の「視差効果を減らす」（disableAnimations）がオンなら動かさない。
class Ripple extends StatefulWidget {
  const Ripple({super.key, required this.child, this.active = true});
  final Widget child;
  final bool active;

  @override
  State<Ripple> createState() => _RippleState();
}

class _RippleState extends State<Ripple> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(Ripple old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final move = widget.active && !MediaQuery.disableAnimationsOf(context);
    if (move && !_c.isAnimating) _c.repeat();
    if (!move && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_c.isAnimating) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
        for (var i = 0; i < 3; i++)
          Builder(builder: (_) {
            final t = (_c.value + i / 3) % 1;
            return Opacity(
              opacity: 0.85 * (1 - t),
              child: Transform.scale(
                scale: 1 + 0.55 * t,
                child: Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.gold, width: 2)),
                ),
              ),
            );
          }),
        child!,
      ]),
    );
  }
}
