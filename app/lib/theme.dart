import 'package:flutter/material.dart';

/// 色はモックの指定どおり。文字色は背景（#F4F6F8 / 白）に対してコントラスト 4.5:1 以上のものだけを使う。
/// 金（gold）は文字には使わず、濃い文字を載せる背景にだけ使う。
abstract final class AppColors {
  static const ai = Color(0xFF17507F); // 藍：主色
  static const text = Color(0xFF14212E);
  static const sub = Color(0xFF4B5F70);
  static const ok = Color(0xFF1F7A5A);
  static const caution = Color(0xFF8F5310);
  static const danger = Color(0xFFC0442C);
  static const gold = Color(0xFFFFC83D);
  static const bg = Color(0xFFF4F6F8);
}

const bodyFont = 'ZenKakuGothicNew';
const numberFont = 'ShipporiMinchoB1';

/// 日付と数字用の文字（Shippori Mincho B1）。入っていない文字は本文の書体で出す。
TextStyle numberStyle(double size, {Color color = AppColors.text, FontWeight weight = FontWeight.w700}) =>
    TextStyle(fontFamily: numberFont, fontFamilyFallback: const [bodyFont], fontSize: size, color: color, fontWeight: weight);

final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.ai, surface: AppColors.bg).copyWith(
    primary: AppColors.ai,
    onSurface: AppColors.text,
    onSurfaceVariant: AppColors.sub,
    error: AppColors.danger,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: bodyFont,
    scaffoldBackgroundColor: AppColors.bg,
    appBarTheme: const AppBarTheme(backgroundColor: AppColors.bg, foregroundColor: AppColors.text, elevation: 0, centerTitle: false),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: buttonShape, minimumSize: const Size(48, 52))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: buttonShape, minimumSize: const Size(48, 52))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: buttonShape)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: Color(0xFFD9E6F1)),
  );
}

/// 白・角丸22のカード
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// 色だけで意味を伝えないよう、必ず文字を添えた小さな札
class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, required this.color, this.icon});
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(border: Border.all(color: color), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );
}

const weekdays = ['月', '火', '水', '木', '金', '土', '日'];

/// 2026-12-14 → 12月14日（月）
String jpDate(String iso) {
  final d = DateTime.parse(iso);
  return '${d.month}月${d.day}日（${weekdays[d.weekday - 1]}）';
}

/// 21000 → ¥21,000
String yen(int v) => '¥${v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';
