import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../theme.dart';

String statusAr(String? s) => const {
      'active': 'نشط', 'suspended': 'موقوف', 'trial': 'تجريبي', 'past_due': 'متأخر',
      'canceled': 'ملغي', 'open': 'مفتوح', 'pending': 'قيد المتابعة', 'closed': 'مغلق',
      'approved': 'مفعّل', 'rejected': 'محظور',
    }[s] ?? (s ?? '-');

Color statusColor(String? s) => switch (s) {
      'active' || 'closed' || 'approved' => Ds.success,
      'trial' || 'pending' => Ds.warn,
      'suspended' || 'past_due' || 'canceled' || 'open' || 'rejected' => Ds.danger,
      _ => Ds.muted,
    };

class StatusChip extends StatelessWidget {
  const StatusChip(this.s, {super.key});
  final String? s;
  @override
  Widget build(BuildContext context) {
    final c = statusColor(s);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: .11), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(statusAr(s), softWrap: false, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

class UnreadBadge extends StatelessWidget {
  const UnreadBadge(this.n, {super.key});
  final int n;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsetsDirectional.only(end: 6),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        constraints: const BoxConstraints(minWidth: 22),
        decoration: BoxDecoration(color: Ds.danger, borderRadius: BorderRadius.circular(12)),
        child: Text(n > 99 ? '99+' : '$n', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
      );
}

/// Shown at the top of the screen so it never covers the buttons the user needs next (submit, pay, nav bar).
void toast(BuildContext c, String m) {
  final h = MediaQuery.of(c).size.height;
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(children: [Icon(m.startsWith('تم') ? Icons.check_circle : Icons.info, size: 20, color: m.startsWith('تم') ? const Color(0xFF5EE0B0) : const Color(0xFFFFC46B)), const SizedBox(width: 10), Expanded(child: Text(m))]),
      behavior: SnackBarBehavior.floating,
      margin: EdgeInsets.fromLTRB(16, 0, 16, h - 140),
      duration: const Duration(seconds: 3),
    ));
}

Future<void> guarded(BuildContext c, Future<void> Function() f, [VoidCallback? after]) async {
  try {
    await f();
    after?.call();
  } catch (e) {
    if (c.mounted) toast(c, e is String ? e : 'تعذر تنفيذ العملية');
  }
}

class Empty extends StatelessWidget {
  const Empty(this.t, {super.key, this.icon = Icons.inbox_outlined});
  final IconData icon;
  final String t;
  @override
  Widget build(BuildContext context) => Center(child: SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(32), child: Reveal(child: Column(mainAxisSize: MainAxisSize.min, children: [EmptyArt(icon: icon), const SizedBox(height: 18), Text(t, textAlign: TextAlign.center, style: const TextStyle(color: Ds.muted, height: 1.6, fontSize: 15, fontWeight: FontWeight.w500))])))));
}

/// Loads data and shows loading / error / content. With [live], reloads quietly
/// (keeps the current content on screen) whenever the stream emits.
class Load<T> extends StatefulWidget {
  const Load({super.key, required this.future, required this.builder, this.live});
  final Future<T> Function() future;
  final Widget Function(BuildContext, T, VoidCallback reload) builder;
  final Stream<void> Function()? live;
  @override
  State<Load<T>> createState() => _LoadState<T>();
}

class _LoadState<T> extends State<Load<T>> {
  late Future<T> f = widget.future();
  T? last;
  bool has = false;
  StreamSubscription<void>? sub;
  Timer? debounce;

  @override
  void initState() {
    super.initState();
    sub = widget.live?.call().listen((_) {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 250), () { if (mounted) reload(); });
    });
  }

  @override
  void dispose() {
    debounce?.cancel();
    sub?.cancel();
    super.dispose();
  }

  void reload() { if (mounted) setState(() { f = widget.future(); }); }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: f,
        builder: (c, s) {
          if (s.connectionState == ConnectionState.done && s.hasData) { last = s.data as T; has = true; }
          if (s.connectionState != ConnectionState.done && !has) return const KeyedSubtree(key: ValueKey('skel'), child: SkelList());
          if (s.hasError && !has) {
            if (s.error is String) return Empty(s.error as String);
            String? code;
            try { code = (s.error as dynamic).code?.toString(); } catch (_) {}
            final safe = code != null && RegExp(r'^[A-Za-z0-9_]{3,10}$').hasMatch(code) ? code : null;
            return Empty(safe == null ? 'غير مسموح أو تعذر التحميل' : 'غير مسموح أو تعذر التحميل\n(رمز الخطأ: $safe)');
          }
          final content = widget.builder(c, (s.connectionState == ConnectionState.done && s.hasData ? s.data : last) as T, reload);
          // skeleton -> content crossfade, once (the key does not change on later reloads)
          return AnimatedSwitcher(duration: const Duration(milliseconds: 280), child: KeyedSubtree(key: const ValueKey('loaded'), child: content));
        },
      );
}
