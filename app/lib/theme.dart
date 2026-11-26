import 'package:material_ui/material_ui.dart';

/// Design tokens. One place for colour, shape, spacing and motion so every screen looks the same.
class Ds {
  static const primary = Color(0xFF0B6B5C), primaryDark = Color(0xFF084C41), primarySoft = Color(0xFFD7EEE8);
  static const accent = Color(0xFFE8833A), accentSoft = Color(0xFFFCE9D8);
  static const bg = Color(0xFFFAF6EF), card = Color(0xFFFFFFFF), alt = Color(0xFFF3ECE0), line = Color(0xFFE6DDCD);
  static const ink = Color(0xFF1F2A27), muted = Color(0xFF5B6663);
  static const success = Color(0xFF1E7B4C), successSoft = Color(0xFFDDF3E6);
  static const warn = Color(0xFF9A4A06), warnSoft = Color(0xFFFEF3C7);
  static const danger = Color(0xFFB42318), dangerSoft = Color(0xFFFEE4E2);
  static const info = Color(0xFF1D5FA8), infoSoft = Color(0xFFDCEAF9);
  static const rCard = 16.0, rInput = 12.0;
  static const fast = Duration(milliseconds: 180), med = Duration(milliseconds: 260);

  static ThemeData theme() {
    final cs = ColorScheme.fromSeed(seedColor: primary, brightness: Brightness.light).copyWith(
      primary: primary, onPrimary: Colors.white, primaryContainer: primarySoft, onPrimaryContainer: primaryDark,
      secondary: accent, tertiary: accent, error: danger, errorContainer: dangerSoft,
      surface: card, onSurface: ink, onSurfaceVariant: muted, outline: line, outlineVariant: line,
      surfaceContainerHighest: alt, surfaceContainerLow: card, surfaceContainer: alt,
    );
    const pill = StadiumBorder();
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      fontFamily: 'Cairo',
      scaffoldBackgroundColor: bg,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      splashFactory: InkSparkle.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      }),
      appBarTheme: const AppBarTheme(backgroundColor: primary, foregroundColor: Colors.white, elevation: 0, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 18, color: Colors.white)),
      cardTheme: CardThemeData(color: card, elevation: 0, margin: const EdgeInsets.only(bottom: 10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rCard), side: const BorderSide(color: line))),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: pill, minimumSize: const Size(64, 48), textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, fontSize: 15))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: pill, foregroundColor: primary, side: const BorderSide(color: primary, width: 1.4), minimumSize: const Size(64, 48), textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, fontSize: 15))),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: pill, foregroundColor: primary, textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700))),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: card,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(rInput), borderSide: const BorderSide(color: line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(rInput), borderSide: const BorderSide(color: line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(rInput), borderSide: const BorderSide(color: primary, width: 2)),
      ),
      chipTheme: ChipThemeData(shape: pill, side: const BorderSide(color: line), backgroundColor: card, selectedColor: primary, secondarySelectedColor: primary, checkmarkColor: Colors.white, labelStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w600, color: ink)),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: card, indicatorColor: primarySoft, elevation: 0, height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(fontFamily: 'Cairo', fontSize: 11, fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600, color: s.contains(WidgetState.selected) ? primaryDark : muted)),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? primaryDark : muted)),
      ),
      navigationRailTheme: const NavigationRailThemeData(backgroundColor: card, indicatorColor: primarySoft),
      dialogTheme: DialogThemeData(backgroundColor: card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)), titleTextStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 18, color: ink)),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24)))),
      snackBarTheme: SnackBarThemeData(backgroundColor: primaryDark, contentTextStyle: const TextStyle(fontFamily: 'Cairo', color: Colors.white, fontWeight: FontWeight.w600), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      dividerTheme: const DividerThemeData(color: line, space: 1),
      segmentedButtonTheme: SegmentedButtonThemeData(style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact, side: const BorderSide(color: line), selectedBackgroundColor: primarySoft, selectedForegroundColor: primaryDark, foregroundColor: muted, textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, fontSize: 13))),
      listTileTheme: const ListTileThemeData(iconColor: primary),
      textTheme: ThemeData.light().textTheme.apply(fontFamily: 'Cairo', bodyColor: ink, displayColor: ink),
    );
  }
}

/// Calm fade + small rise when a list item first appears. Skipped when the user asks for less motion.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final ms = 220 + (index > 6 ? 6 : index) * 40;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * 14), child: c)),
      child: child,
    );
  }
}

/// Soft inline notice (warning, info, success, error) instead of a loud flat banner.
class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.kind = 'info'});
  final String text, kind;
  @override
  Widget build(BuildContext context) {
    final (fg, bg, ic) = switch (kind) {
      'warn' => (Ds.warn, Ds.warnSoft, Icons.info_outline),
      'danger' => (Ds.danger, Ds.dangerSoft, Icons.error_outline),
      'success' => (Ds.success, Ds.successSoft, Icons.check_circle_outline),
      _ => (Ds.info, Ds.infoSoft, Icons.info_outline),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Ds.rInput), border: Border.all(color: fg.withValues(alpha: .25))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(ic, size: 18, color: fg),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: fg, fontSize: 12.5, height: 1.5, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}

/// Fades the content in again whenever [trigger] changes, without rebuilding the child (page state survives).
class TabFade extends StatefulWidget {
  const TabFade({super.key, required this.trigger, required this.child});
  final int trigger;
  final Widget child;
  @override
  State<TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<TabFade> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: Ds.med, value: 1);
  @override
  void didUpdateWidget(TabFade old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) c.forward(from: 0);
  }

  @override
  void dispose() { c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: c, curve: Curves.easeOut);
    return FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .012), end: Offset.zero).animate(a), child: widget.child));
  }
}
