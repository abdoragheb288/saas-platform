import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../features.dart';
import '../theme.dart';
import 'common.dart';

/// Inside an open order (kitchen tab): pick a course for each line and fire the next course when the table is ready.
/// Shows only when the courses feature is on and the order is not closed.
class CoursePanel extends StatelessWidget {
  const CoursePanel({super.key, required this.repo, required this.order, required this.onChanged});
  final Repo repo;
  final Rec order;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    if (!Features.of(context).on('courses') || order['paid_at'] != null) return const SizedBox.shrink();
    final items = ((order['order_items'] as List?) ?? const []).cast<Map<String, dynamic>>().where((i) => i['id'] != null).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final fired = (order['fired_courses'] as num?)?.toInt() ?? 1;
    final held = items.where((i) => ((i['course'] as num?)?.toInt() ?? 1) > fired).length;
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Ds.alt, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('الأدوار • مطلوق لحد الدور $fired', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        for (final i in items)
          Row(children: [
            Expanded(child: Text('${i['name']}  (${i['qty']})', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: ((i['course'] as num?)?.toInt() ?? 1) > fired ? Ds.muted : Ds.ink))),
            PopupMenuButton<int>(
              tooltip: 'دور الصنف',
              onSelected: (c) => guarded(context, () => repo.setItemCourse(i['id'] as String, c), onChanged),
              itemBuilder: (_) => [for (var c = 1; c <= 5; c++) PopupMenuItem(value: c, child: Text('الدور $c'))],
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8), child: Text('الدور ${(i['course'] as num?)?.toInt() ?? 1}', style: const TextStyle(color: Ds.primary, fontWeight: FontWeight.w700, fontSize: 13))),
            ),
          ]),
        if (held > 0)
          OutlinedButton.icon(
            onPressed: () => guarded(context, () async { await repo.fireNextCourse(order['id'] as String); }, onChanged),
            icon: const Icon(Icons.local_fire_department_outlined), label: const Text('اطلق الدور التالي'),
          ),
      ]),
    );
  }
}

/// Big order numbers for a screen near the counter: being prepared on one side, ready on the other.
class ReadyBoardPage extends StatelessWidget {
  const ReadyBoardPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('شاشة الدور')),
        body: Load<List<Rec>>(
          future: () => repo.openOrders(tenantId),
          live: () => repo.changes(['orders']),
          builder: (c, orders, reload) {
            Widget col(String title, String st, Color tone) {
              final nums = orders.where((o) => o['status'] == st).map((o) => '${o['number']}').toList();
              return Expanded(child: Container(
                margin: const EdgeInsets.all(6), padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: tone.withValues(alpha: .1), borderRadius: BorderRadius.circular(Ds.rCard)),
                child: Column(children: [
                  Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: tone)),
                  const SizedBox(height: 10),
                  Expanded(child: nums.isEmpty
                      ? const Center(child: Text('—', style: TextStyle(color: Ds.muted, fontSize: 24)))
                      : SingleChildScrollView(child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                          for (final n in nums) Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: tone.withValues(alpha: .4))),
                            child: Text(n, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: tone)),
                          ),
                        ]))),
                ]),
              ));
            }
            return Padding(padding: const EdgeInsets.all(8), child: Row(children: [col('جاهز', 'ready', Ds.success), col('بيتحضّر', 'preparing', Ds.warn)]));
          },
        ),
      );
}

const _resLabel = {'booked': 'محجوز', 'seated': 'قاعد', 'done': 'خلّص', 'cancelled': 'اتلغى', 'no_show': 'ماجاش'};

String _two(int n) => n.toString().padLeft(2, '0');
String _when(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}  ${_two(d.hour)}:${_two(d.minute)}';

/// Table, time and party size. Open ones first; a tap changes the status.
class ReservationsPage extends StatelessWidget {
  const ReservationsPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الحجوزات')),
        body: Load<List<Rec>>(
          future: () => repo.reservations(tenantId, DateTime.now().subtract(const Duration(hours: 12))),
          live: () => repo.changes(['reservations']),
          builder: (c, list, reload) => ListView(padding: const EdgeInsets.all(12), children: [
            Align(alignment: AlignmentDirectional.centerStart, child: FilledButton.icon(
              onPressed: () async {
                final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: c, builder: (_) => _NewReservation(repo: repo, tenantId: tenantId));
                if (ok == true) reload();
              },
              icon: const Icon(Icons.add), label: const Text('حجز جديد'),
            )),
            const SizedBox(height: 10),
            if (list.isEmpty) const Empty('مفيش حجوزات جاية', icon: Icons.event_seat_outlined),
            for (var i = 0; i < list.length; i++)
              Reveal(index: i, child: Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: Colors.transparent,
                  child: ListTile(
                    title: Text('${list[i]['name']} • ${list[i]['party']} أفراد', maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${_when(DateTime.parse('${list[i]['at']}').toLocal())}${list[i]['table_label'] == null ? '' : ' • طاولة ${list[i]['table_label']}'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'الحالة',
                      onSelected: (s) => guarded(c, () => repo.setReservationStatus(list[i]['id'] as String, s), reload),
                      itemBuilder: (_) => [for (final e in _resLabel.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
                      child: Padding(padding: const EdgeInsets.all(8), child: Text(_resLabel['${list[i]['status']}'] ?? '', style: TextStyle(fontWeight: FontWeight.w700, color: list[i]['status'] == 'booked' ? Ds.primary : Ds.muted))),
                    ),
                  ),
                ),
              )),
          ]),
        ),
      );
}

class _NewReservation extends StatefulWidget {
  const _NewReservation({required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  State<_NewReservation> createState() => _NewReservationState();
}

class _NewReservationState extends State<_NewReservation> {
  final name = TextEditingController(), phone = TextEditingController(), table = TextEditingController(), party = TextEditingController(text: '2');
  DateTime? at;
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final p = int.tryParse(party.text.trim());
    final ok = name.text.trim().isNotEmpty && p != null && p >= 1 && p <= 50 && at != null;
    return SafeArea(child: Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('حجز جديد', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        TextField(controller: name, maxLength: 80, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'الاسم')),
        TextField(controller: phone, keyboardType: TextInputType.phone, maxLength: 30, decoration: const InputDecoration(labelText: 'الموبايل (اختياري)')),
        Row(children: [
          Expanded(child: TextField(controller: party, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'عدد الأفراد'))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: table, maxLength: 30, decoration: const InputDecoration(labelText: 'الطاولة (اختياري)'))),
        ]),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () async {
            final now = DateTime.now();
            final d = await showDatePicker(context: context, initialDate: at ?? now, firstDate: now, lastDate: now.add(const Duration(days: 365)));
            if (d == null || !context.mounted) return;
            final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(at ?? now.add(const Duration(hours: 2))));
            if (t != null) setState(() => at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
          },
          icon: const Icon(Icons.event_outlined), label: Text(at == null ? 'اليوم والساعة' : _when(at!)),
        ),
        const SizedBox(height: 10),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: !ok || busy ? null : () async {
            setState(() => busy = true);
            await guarded(context, () async { await widget.repo.createReservation(widget.tenantId, name.text.trim(), phone.text.trim().isEmpty ? null : phone.text.trim(), p, at!, table.text.trim().isEmpty ? null : table.text.trim(), null); }, () { if (mounted) Navigator.pop(context, true); });
            if (mounted) setState(() => busy = false);
          },
          child: const Text('احجز'),
        ),
      ])),
    ));
  }
}

String _n(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

/// Owner / manager: best and worst items by sales and margin, and items whose food cost is high. Never guesses a missing cost.
class MenuEngineeringPage extends StatelessWidget {
  const MenuEngineeringPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  /// Star: sells well and earns well. Workhorse: sells well, low margin. Puzzle: earns well, sells less. Dog: neither.
  static String klass(Rec r, num avgQty, num avgMargin) {
    final popular = (r['qty'] as num) >= avgQty * .7;
    final margin = ((r['margin'] as num) / (r['qty'] as num));
    final rich = margin >= avgMargin;
    return popular ? (rich ? 'نجم' : 'شغّال') : (rich ? 'محتاج دفعة' : 'ضعيف');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('هندسة المنيو')),
        body: Load<List<Rec>>(
          future: () => repo.menuEngineering(tenantId, DateTime.now().subtract(const Duration(days: 30)), null),
          builder: (c, rows, reload) {
            final known = rows.where((r) => r['cost_known'] == true && (r['qty'] as num) > 0).toList();
            final avgQty = known.isEmpty ? 0 : known.fold<num>(0, (a, r) => a + (r['qty'] as num)) / known.length;
            final totalQty = known.fold<num>(0, (a, r) => a + (r['qty'] as num));
            final avgMargin = totalQty == 0 ? 0 : known.fold<num>(0, (a, r) => a + (r['margin'] as num)) / totalQty;
            return ListView(padding: const EdgeInsets.all(12), children: [
              const Notice('آخر 30 يوم، من الطلبات المدفوعة. التكلفة من الوصفات ومتوسط تكلفة الخامات. صنف من غير تكلفة معروفة مبيتحسبلوش هامش.'),
              if (rows.isEmpty) const Empty('مفيش مبيعات في آخر 30 يوم', icon: Icons.insights_outlined),
              for (var i = 0; i < rows.length; i++)
                Reveal(index: i, child: Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${rows[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text('اتباع ${rows[i]['qty']} • إيراد ${_n(rows[i]['revenue'] as num)} ج', style: const TextStyle(color: Ds.muted, fontSize: 12.5)),
                      if (rows[i]['cost_known'] == true) Text('هامش ${_n(rows[i]['margin'] as num)} ج • تكلفة ${((rows[i]['unit_cost'] as num) * (rows[i]['qty'] as num) / ((rows[i]['revenue'] as num) == 0 ? 1 : (rows[i]['revenue'] as num)) * 100).round()}% من السعر', style: const TextStyle(color: Ds.muted, fontSize: 12.5)),
                    ])),
                    if (rows[i]['cost_known'] == true) ...[
                      if ((rows[i]['unit_cost'] as num) * (rows[i]['qty'] as num) > (rows[i]['revenue'] as num) * .35) const Padding(padding: EdgeInsetsDirectional.only(end: 8), child: Icon(Icons.warning_amber_rounded, color: Ds.danger, size: 20)),
                      Text(klass(rows[i], avgQty, avgMargin), style: const TextStyle(fontWeight: FontWeight.w700, color: Ds.primary)),
                    ] else
                      const Text('التكلفة مجهولة', style: TextStyle(color: Ds.muted, fontSize: 12.5)),
                  ])),
                )),
            ]);
          },
        ),
      );
}
