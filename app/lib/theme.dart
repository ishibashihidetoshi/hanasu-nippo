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
  static const moon = Color(0xFFFFE7A6); // 三日月
  static const bg = Color(0xFFF4F6F8);
  // モックで使われている補助の色
  static const night = Color(0xFF0F2F4D); // 録音中の背景
  static const nightSub = Color(0xFFBECDDC); // 夜背景の上の補助文字
  static const wave = Color(0xFF9FC6E8);
  static const insight = Color(0xFF5A4A8F); // 気づき・課題の印
  static const memo = Color(0xFF5A7186); // メモの印・選ばれていないタブ
  static const cautionBg = Color(0xFFFFF6DC);
  static const cautionText = Color(0xFF5C3A0E);
  static const okBg = Color(0xFFE6F2EC);
  static const okText = Color(0xFF1F5E46);
  static const iconBg = Color(0xFFEEF3F8);
  static const line = Color(0xFFE3E8ED);
  static const field = Color(0xFFC9D3DC);
  static const paleAi = Color(0xFFDCE8F3);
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

/// 色だけで意味を伝えないよう、必ず文字を添えた小さな札（モックの塗りつぶしの札）
class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, required this.color, this.background, this.icon});
  final String label;
  final Color color;
  final Color? background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          border: background == null ? Border.all(color: color) : null,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Flexible(child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700))),
        ]),
      );
}

/// 見出しの前の小さな丸（色は飾り。意味は必ず見出しの文字で伝える）
class Dot extends StatelessWidget {
  const Dot(this.color, {super.key});
  final Color color;
  @override
  Widget build(BuildContext context) =>
      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// 薄い青の四角いアイコンボタン（コピー・鉛筆）
class SquareIconButton extends StatelessWidget {
  const SquareIconButton({super.key, required this.icon, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 18, color: AppColors.ai),
        style: IconButton.styleFrom(
          backgroundColor: AppColors.iconBg,
          minimumSize: const Size(44, 44), // 押しやすさのため 44pt 以上
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
}

const weekdays = ['月', '火', '水', '木', '金', '土', '日'];

/// 2026-12-14 → 2026年12月14日（月）
String jpFullDate(String iso) => '${DateTime.parse(iso).year}年${jpDate(iso)}';

/// 2026-12-14 → 12月14日（月）
String jpDate(String iso) {
  final d = DateTime.parse(iso);
  return '${d.month}月${d.day}日（${weekdays[d.weekday - 1]}）';
}

/// 21000 → ¥21,000
String yen(int v) => '¥${v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';
