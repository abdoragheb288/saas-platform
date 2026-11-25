import 'package:material_ui/material_ui.dart';

String statusAr(String? s) => const {
      'active': 'نشط', 'suspended': 'موقوف', 'trial': 'تجريبي', 'past_due': 'متأخر',
      'canceled': 'ملغي', 'open': 'مفتوح', 'pending': 'قيد المتابعة', 'closed': 'مغلق',
    }[s] ?? (s ?? '-');

Color statusColor(String? s) => switch (s) {
      'active' || 'closed' => Colors.green,
      'trial' || 'pending' => Colors.orange,
      'suspended' || 'past_due' || 'canceled' || 'open' => Colors.red,
      _ => Colors.grey,
    };

class StatusChip extends StatelessWidget {
  const StatusChip(this.s, {super.key});
  final String? s;
  @override
  Widget build(BuildContext context) {
    final c = statusColor(s);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
      child: Text(statusAr(s), softWrap: false, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<void> guarded(BuildContext c, Future<void> Function() f, [VoidCallback? after]) async {
  try {
    await f();
    after?.call();
  } catch (e) {
    if (c.mounted) toast(c, e is String ? e : 'تعذر تنفيذ العملية');
  }
}

class Empty extends StatelessWidget {
  const Empty(this.t, {super.key});
  final String t;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(40), child: Text(t, style: const TextStyle(color: Colors.grey))));
}

/// Loads data once and shows loading / error / content.
class Load<T> extends StatefulWidget {
  const Load({super.key, required this.future, required this.builder});
  final Future<T> Function() future;
  final Widget Function(BuildContext, T, VoidCallback reload) builder;
  @override
  State<Load<T>> createState() => _LoadState<T>();
}

class _LoadState<T> extends State<Load<T>> {
  late Future<T> f = widget.future();
  void reload() => setState(() => f = widget.future());
  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: f,
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (s.hasError) return Empty(s.error is String ? s.error as String : 'غير مسموح أو تعذر التحميل');
          return widget.builder(c, s.data as T, reload);
        },
      );
}
