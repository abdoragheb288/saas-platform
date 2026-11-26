import 'dart:math' as math;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

/// Design system "Ink & Indigo": cool neutral canvas, near-black ink, one confident indigo accent,
/// and semantic colours used only for state. Product tiles borrow a tonal hue family so the grid is scannable.
class Ds {
  // accent
  static const primary = Color(0xFF4338CA), primaryDark = Color(0xFF312E81), primarySoft = Color(0xFFE8E9FD);
  // secondary warm accent (kitchen urgency, highlights)
  static const accent = Color(0xFFD97706), accentSoft = Color(0xFFFDF0D9);
  // neutrals
  static const bg = Color(0xFFF2F3F8), card = Color(0xFFFFFFFF), alt = Color(0xFFE9EAF2), line = Color(0xFFE1E3EE);
  static const ink = Color(0xFF12142B), muted = Color(0xFF596079), inkSoft = Color(0xFF1E2140);
  // semantic
  static const success = Color(0xFF0B7A56), successSoft = Color(0xFFDDF4EA);
  static const warn = Color(0xFF9A5200), warnSoft = Color(0xFFFEF0D2);
  static const danger = Color(0xFFC8243A), dangerSoft = Color(0xFFFDE4E8);
  static const info = Color(0xFF1F5FBF), infoSoft = Color(0xFFDFEBFC);
  // shape + motion
  static const rCard = 20.0, rInput = 14.0, rTile = 22.0;
  static const fast = Duration(milliseconds: 160), med = Duration(milliseconds: 280), slow = Duration(milliseconds: 520);
  static const ease = Curves.easeOutCubic;
  // elevation: two layered soft shadows, tinted with ink rather than pure black
  static final e1 = [BoxShadow(color: ink.withValues(alpha: .05), blurRadius: 2, offset: const Offset(0, 1)), BoxShadow(color: ink.withValues(alpha: .06), blurRadius: 12, offset: const Offset(0, 4))];
  static final e2 = [BoxShadow(color: ink.withValues(alpha: .08), blurRadius: 4, offset: const Offset(0, 2)), BoxShadow(color: ink.withValues(alpha: .12), blurRadius: 28, offset: const Offset(0, 12))];

  // tonal hue families for product tiles: (soft background, strong foreground). All fg/bg pairs are >= 4.5:1.
  static const _hues = <(Color, Color)>[
    (Color(0xFFE6E8FF), Color(0xFF3B33B8)), // indigo
    (Color(0xFFFFE9DC), Color(0xFF9A3E0A)), // clay
    (Color(0xFFD9F1F7), Color(0xFF0B6479)), // lagoon
    (Color(0xFFFCE3EF), Color(0xFFA11D5C)), // rose
    (Color(0xFFFBF0C8), Color(0xFF7A5A00)), // sand
    (Color(0xFFE9E1FB), Color(0xFF5B2FB0)), // violet
    (Color(0xFFDDF2E4), Color(0xFF14663C)), // moss
    (Color(0xFFE3EAF3), Color(0xFF2B4A6F)), // slate
  ];
  static (Color, Color) hue(String key) {
    var h = 0;
    for (final c in key.runes) { h = (h * 31 + c) & 0x7fffffff; }
    return _hues[h % _hues.length];
  }

  static const _f = 'Plex';
  static ThemeData theme() {
    final cs = ColorScheme.fromSeed(seedColor: primary, brightness: Brightness.light).copyWith(
      primary: primary, onPrimary: Colors.white, primaryContainer: primarySoft, onPrimaryContainer: primaryDark,
      secondary: accent, tertiary: accent, error: danger, errorContainer: dangerSoft,
      surface: card, onSurface: ink, onSurfaceVariant: muted, outline: line, outlineVariant: line,
      surfaceContainerHighest: alt, surfaceContainerLow: card, surfaceContainer: alt,
    );
    const pill = StadiumBorder();
    final base = ThemeData.light().textTheme.apply(fontFamily: _f, bodyColor: ink, displayColor: ink);
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      fontFamily: _f,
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
      textTheme: base.copyWith(
        headlineSmall: base.headlineSmall?.copyWith(fontWeight: FontWeight.w700, fontSize: 24, height: 1.3),
        titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 20, height: 1.35),
        titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontSize: 16, height: 1.4),
        bodyMedium: base.bodyMedium?.copyWith(fontSize: 14, height: 1.5),
        labelLarge: base.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      appBarTheme: const AppBarTheme(backgroundColor: bg, foregroundColor: ink, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: TextStyle(fontFamily: _f, fontWeight: FontWeight.w700, fontSize: 20, color: ink)),
      cardTheme: CardThemeData(color: card, elevation: 1.5, shadowColor: ink.withValues(alpha: .14), surfaceTintColor: Colors.transparent, margin: const EdgeInsets.only(bottom: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rCard))),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), minimumSize: const Size(64, 50), textStyle: const TextStyle(fontFamily: _f, fontWeight: FontWeight.w600, fontSize: 15))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), foregroundColor: ink, side: const BorderSide(color: line, width: 1.5), minimumSize: const Size(64, 50), textStyle: const TextStyle(fontFamily: _f, fontWeight: FontWeight.w600, fontSize: 15))),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: pill, foregroundColor: primary, textStyle: const TextStyle(fontFamily: _f, fontWeight: FontWeight.w600))),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(rInput), borderSide: const BorderSide(color: line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(rInput), borderSide: const BorderSide(color: line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(rInput), borderSide: const BorderSide(color: primary, width: 2)),
      ),
      chipTheme: ChipThemeData(shape: pill, side: const BorderSide(color: line), backgroundColor: card, selectedColor: ink, secondarySelectedColor: ink, checkmarkColor: Colors.white, labelStyle: const TextStyle(fontFamily: _f, fontWeight: FontWeight.w600, color: ink)),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: card, indicatorColor: primarySoft, elevation: 0, height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(fontFamily: _f, fontSize: 11, fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500, color: s.contains(WidgetState.selected) ? primaryDark : muted)),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? primaryDark : muted)),
      ),
      navigationRailTheme: const NavigationRailThemeData(backgroundColor: card, indicatorColor: primarySoft),
      dialogTheme: DialogThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)), titleTextStyle: const TextStyle(fontFamily: _f, fontWeight: FontWeight.w700, fontSize: 18, color: ink)),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent, showDragHandle: true, shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
      snackBarTheme: SnackBarThemeData(backgroundColor: ink, contentTextStyle: const TextStyle(fontFamily: _f, color: Colors.white, fontWeight: FontWeight.w500), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      dividerTheme: const DividerThemeData(color: line, space: 1),
      segmentedButtonTheme: SegmentedButtonThemeData(style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact, side: const BorderSide(color: line), backgroundColor: card, selectedBackgroundColor: ink, selectedForegroundColor: Colors.white, foregroundColor: muted, textStyle: const TextStyle(fontFamily: _f, fontWeight: FontWeight.w600, fontSize: 13))),
      listTileTheme: ListTileThemeData(iconColor: primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rCard))),
      dataTableTheme: const DataTableThemeData(headingRowColor: WidgetStatePropertyAll(Color(0xFFF6F7FB)), headingTextStyle: TextStyle(fontFamily: _f, fontWeight: FontWeight.w700, fontSize: 13, color: muted), dataTextStyle: TextStyle(fontFamily: _f, fontSize: 14, color: ink), dividerThickness: .6),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: primary),
    );
  }
}

bool reduceMotion(BuildContext c) => MediaQuery.maybeDisableAnimationsOf(c) ?? false;

/// Calm fade + small rise when a list item first appears. Skipped when the user asks for less motion.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;
  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    final ms = 260 + (index > 8 ? 8 : index) * 45;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * 18), child: c)),
      child: child,
    );
  }
}

/// Press feedback: the surface shrinks while a finger is down, grows a touch on hover (web), springs back on release.
/// [onTapAt] also reports where the tap landed (global), used to launch the add-to-cart flight.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, required this.onTap, this.scale = .96, this.onTapAt});
  final Widget child;
  final VoidCallback? onTap;
  final void Function(Offset global)? onTapAt;
  final double scale;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool down = false, hover = false;
  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final s = still ? 1.0 : (down ? widget.scale : (hover ? 1.02 : 1.0));
    return MouseRegion(
      cursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) { setState(() => down = true); widget.onTapAt?.call(d.globalPosition); },
        onTapCancel: () => setState(() => down = false),
        onTapUp: (_) => setState(() => down = false),
        onTap: widget.onTap == null ? null : () { HapticFeedback.selectionClick(); widget.onTap!(); },
        child: AnimatedScale(scale: s, duration: Duration(milliseconds: down ? 90 : 180), curve: down ? Curves.easeOut : Curves.easeOutBack, child: widget.child),
      ),
    );
  }
}

/// Counts from the previous value to the new one (cart total, report figures).
class AnimatedMoney extends StatefulWidget {
  const AnimatedMoney(this.value, {super.key, required this.style, required this.fmt});
  final num value;
  final TextStyle style;
  final String Function(num) fmt;
  @override
  State<AnimatedMoney> createState() => _AnimatedMoneyState();
}

class _AnimatedMoneyState extends State<AnimatedMoney> {
  late num from = widget.value;
  @override
  void didUpdateWidget(AnimatedMoney old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) from = old.value;
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return Text(widget.fmt(widget.value), style: widget.style);
    return TweenAnimationBuilder<double>(
      key: ValueKey(widget.value),
      tween: Tween(begin: from.toDouble(), end: widget.value.toDouble()),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text(widget.fmt(v == widget.value.toDouble() ? widget.value : v.roundToDouble()), style: widget.style),
    );
  }
}

/// Tonal monogram avatar: first letter of a name on one of the tile hue families.
class Mono extends StatelessWidget {
  const Mono(this.name, {super.key, this.size = 42});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final (hb, hf) = Ds.hue(name);
    final t = name.trim();
    return Container(width: size, height: size, alignment: Alignment.center, decoration: BoxDecoration(color: hb, borderRadius: BorderRadius.circular(size * .32)), child: Text(t.isEmpty ? '؟' : String.fromCharCode(t.runes.first), style: TextStyle(color: hf, fontWeight: FontWeight.w700, fontSize: size * .45, height: 1.2)));
  }
}

/// Soft inline notice (warning, info, success, error).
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
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Ds.rInput + 2)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(ic, size: 19, color: fg),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: fg, fontSize: 13, height: 1.55, fontWeight: FontWeight.w500))),
      ]),
    );
  }
}

/// Shared-axis tab transition: when [trigger] changes the content slides in from the side the new tab sits on
/// while fading, without rebuilding the child (page state survives).
class TabFade extends StatefulWidget {
  const TabFade({super.key, required this.trigger, required this.child});
  final int trigger;
  final Widget child;
  @override
  State<TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<TabFade> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 320), value: 1);
  double dir = 0;
  @override
  void didUpdateWidget(TabFade old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger && !reduceMotion(context)) {
      // in RTL a higher tab index sits further left: content enters from the left (negative x)
      dir = widget.trigger > old.trigger ? -1 : 1;
      c.forward(from: 0);
    }
  }

  @override
  void dispose() { c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: c, curve: Curves.easeOutCubic);
    return FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: Offset(.07 * dir, 0), end: Offset.zero).animate(a), child: widget.child));
  }
}

/// Shimmering placeholder block for loading states.
class Skel extends StatefulWidget {
  const Skel({super.key, this.w, this.h = 16, this.r = 10});
  final double? w;
  final double h, r;
  @override
  State<Skel> createState() => _SkelState();
}

class _SkelState extends State<Skel> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();
  @override
  void dispose() { c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (_, _) {
          final t = reduceMotion(context) ? .5 : c.value;
          return Container(
            width: widget.w, height: widget.h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.r),
              gradient: LinearGradient(begin: Alignment(-1.5 + t * 3, 0), end: Alignment(-.5 + t * 3, 0), colors: const [Ds.alt, Color(0xFFF5F6FB), Ds.alt]),
            ),
          );
        },
      );
}

/// Loading skeleton shaped like a list of cards.
class SkelList extends StatelessWidget {
  const SkelList({super.key, this.rows = 4});
  final int rows;
  Widget _row() => Container(
        margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Skel(w: 40, h: 40, r: 20), SizedBox(width: 12), Expanded(child: Skel(h: 14)), SizedBox(width: 40)]),
          SizedBox(height: 14), Skel(w: 180, h: 12), SizedBox(height: 8), Skel(w: 120, h: 12),
        ]),
      );
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final kids = [for (var i = 0; i < rows; i++) _row()];
        // a scrolling list only when the parent gives it a height; inside an unbounded parent it sizes to its rows
        if (box.hasBoundedHeight) return ClipRect(child: OverflowBox(alignment: Alignment.topCenter, maxHeight: double.infinity, child: Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, children: kids))));
        return Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, children: kids));
      });
}

/// Hand-drawn illustration used for empty states: layered soft shapes around an icon.
class EmptyArt extends StatelessWidget {
  const EmptyArt({super.key, required this.icon, this.size = 120});
  final IconData icon;
  final double size;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1), duration: const Duration(milliseconds: 700), curve: Curves.easeOutBack,
        builder: (_, v, c) => Opacity(opacity: v.clamp(0, 1), child: Transform.scale(scale: .85 + .15 * v, child: Transform.rotate(angle: (1 - v) * -.12, child: c))),
        child: SizedBox(
        width: size, height: size,
        child: Stack(alignment: Alignment.center, children: [
          CustomPaint(size: Size(size, size), painter: _BlobPainter()),
          Container(
            width: size * .52, height: size * .52,
            decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(size * .16), boxShadow: Ds.e2),
            child: Icon(icon, size: size * .26, color: Ds.primary),
          ),
        ]),
      ));
}

class _BlobPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final m = s.center(Offset.zero);
    c.drawCircle(m, s.width * .46, Paint()..color = Ds.primarySoft);
    c.drawCircle(m.translate(-s.width * .36, -s.height * .3), s.width * .07, Paint()..color = Ds.accentSoft);
    c.drawCircle(m.translate(s.width * .38, s.height * .26), s.width * .05, Paint()..color = Ds.primary.withValues(alpha: .35));
    final r = Paint()..color = Ds.primary.withValues(alpha: .25)..style = PaintingStyle.stroke..strokeWidth = 2;
    c.drawArc(Rect.fromCircle(center: m, radius: s.width * .5), -.4, 1.1, false, r);
  }
  @override
  bool shouldRepaint(_) => false;
}

/// Login backdrop: dark ink field with soft indigo glow and a woven ring pattern.
class LoginArt extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final rect = Offset.zero & s;
    c.drawRect(rect, Paint()..shader = const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF1B1A4B), Color(0xFF0E1026)]).createShader(rect));
    final glow = Paint()..shader = RadialGradient(colors: [Ds.primary.withValues(alpha: .55), Colors.transparent]).createShader(Rect.fromCircle(center: Offset(s.width * .85, s.height * .1), radius: s.width * .7));
    c.drawRect(rect, glow);
    final glow2 = Paint()..shader = RadialGradient(colors: [const Color(0xFFD97706).withValues(alpha: .28), Colors.transparent]).createShader(Rect.fromCircle(center: Offset(s.width * .1, s.height * .95), radius: s.width * .55));
    c.drawRect(rect, glow2);
    final ring = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = Colors.white.withValues(alpha: .09);
    for (var i = 1; i <= 7; i++) {
      c.drawCircle(Offset(s.width * .85, s.height * .1), i * s.width * .12, ring);
    }
    final dot = Paint()..color = Colors.white.withValues(alpha: .12);
    for (var x = 0; x < 9; x++) {
      for (var y = 0; y < 4; y++) {
        c.drawCircle(Offset(18 + x * 16.0, s.height - 24 - y * 16.0), 1.6, dot);
      }
    }
  }
  @override
  bool shouldRepaint(_) => false;
}

/// Horizontal share bar (e.g. cash vs card).
class SplitBar extends StatelessWidget {
  const SplitBar({super.key, required this.parts});
  final List<(double, Color)> parts;
  @override
  Widget build(BuildContext context) {
    final total = parts.fold<double>(0, (a, p) => a + p.$1);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(height: 12, child: total <= 0
          ? const ColoredBox(color: Ds.alt, child: SizedBox.expand())
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1), duration: Ds.slow, curve: Ds.ease,
              builder: (_, v, _) => Row(textDirection: TextDirection.rtl, children: [
                for (final p in parts) if (p.$1 > 0) Expanded(flex: math.max(1, (p.$1 / total * 1000 * v).round()), child: Container(margin: const EdgeInsetsDirectional.only(start: 2), color: p.$2)),
              ]),
            )),
    );
  }
}

/// Animated success tick shown over the screen for a moment (payment recorded, order saved).
void showSuccessCheck(BuildContext context, {String? label}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late OverlayEntry e;
  e = OverlayEntry(builder: (_) => _SuccessCheck(label: label, onDone: () => e.remove(), still: reduceMotion(context)));
  overlay.insert(e);
}

class _SuccessCheck extends StatefulWidget {
  const _SuccessCheck({required this.onDone, required this.still, this.label});
  final VoidCallback onDone;
  final bool still;
  final String? label;
  @override
  State<_SuccessCheck> createState() => _SuccessCheckState();
}

class _SuccessCheckState extends State<_SuccessCheck> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.still ? 700 : 1300))
    ..forward().whenComplete(() { if (mounted) widget.onDone(); });
  @override
  void dispose() { c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: c,
          builder: (_, _) {
            final t = c.value;
            final inT = Curves.easeOutBack.transform((t / .3).clamp(0, 1));
            final tick = Curves.easeInOut.transform(((t - .15) / .4).clamp(0, 1));
            final out = t > .78 ? 1 - (t - .78) / .22 : 1.0;
            return Opacity(
              opacity: out.clamp(0, 1),
              child: Center(
                child: Transform.scale(
                  scale: widget.still ? 1 : .6 + .4 * inT,
                  child: Container(
                    width: 150, padding: const EdgeInsets.symmetric(vertical: 22),
                    decoration: BoxDecoration(color: Ds.ink.withValues(alpha: .94), borderRadius: BorderRadius.circular(28), boxShadow: Ds.e2),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(width: 64, height: 64, child: CustomPaint(painter: _TickPainter(widget.still ? 1 : tick))),
                      if (widget.label != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(widget.label!, style: const TextStyle(fontFamily: 'Plex', color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15, decoration: TextDecoration.none))),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      );
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.p);
  final double p;
  @override
  void paint(Canvas c, Size s) {
    final ring = Paint()..color = const Color(0xFF34D399)..style = PaintingStyle.stroke..strokeWidth = 4.5..strokeCap = StrokeCap.round;
    c.drawArc(Rect.fromLTWH(3, 3, s.width - 6, s.height - 6), -math.pi / 2, 2 * math.pi * p, false, ring);
    final path = Path()..moveTo(s.width * .27, s.height * .52)..lineTo(s.width * .44, s.height * .68)..lineTo(s.width * .74, s.height * .35);
    for (final m in path.computeMetrics()) {
      c.drawPath(m.extractPath(0, m.length * p), ring..strokeWidth = 5);
    }
  }
  @override
  bool shouldRepaint(_TickPainter o) => o.p != p;
}

/// A small dot that flies from [from] to [to] (global positions) and fades: the add-to-cart flight.
void flyDot(BuildContext context, Offset from, Offset to, {Color color = Ds.primary}) {
  if (reduceMotion(context)) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late OverlayEntry e;
  e = OverlayEntry(builder: (_) => _FlyDot(from: from, to: to, color: color, onDone: () => e.remove()));
  overlay.insert(e);
}

class _FlyDot extends StatefulWidget {
  const _FlyDot({required this.from, required this.to, required this.color, required this.onDone});
  final Offset from, to;
  final Color color;
  final VoidCallback onDone;
  @override
  State<_FlyDot> createState() => _FlyDotState();
}

class _FlyDotState extends State<_FlyDot> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520))..forward().whenComplete(() { if (mounted) widget.onDone(); });
  @override
  void dispose() { c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Stack(children: [AnimatedBuilder(
          animation: c,
          builder: (_, _) {
            final t = Curves.easeInOutCubic.transform(c.value);
            // arc: rise above the straight line in the middle of the flight
            final p = Offset.lerp(widget.from, widget.to, t)! + Offset(0, -70 * math.sin(math.pi * t));
            final size = 22 * (1 - .55 * t);
            return Positioned(left: p.dx - size / 2, top: p.dy - size / 2, child: Opacity(opacity: (1 - math.max(0.0, t - .8) * 5).clamp(0.0, 1.0), child: Container(width: size, height: size, decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle, boxShadow: [BoxShadow(color: widget.color.withValues(alpha: .45), blurRadius: 10)]))));
          },
        )]),
      );
}
