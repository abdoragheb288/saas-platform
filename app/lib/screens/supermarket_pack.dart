import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../theme.dart';
import 'common.dart';

/// Parked carts. Tapping one gives its lines back to the cashier and removes the hold.
Future<List<dynamic>?> pickHeldCart(BuildContext context, Repo repo, String tenantId) => showModalBottomSheet<List<dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .7),
        child: Load<List<Rec>>(
          future: () => repo.heldCarts(tenantId),
          builder: (c, list, reload) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(18, 0, 18, 18), children: [
            const Text('السلات المعلّقة', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
            const SizedBox(height: 8),
            if (list.isEmpty) const Empty('مفيش سلات معلّقة', icon: Icons.pause_circle_outline),
            for (final h in list)
              Card(margin: const EdgeInsets.only(bottom: 8), child: Material(color: Colors.transparent, child: ListTile(
                title: Text('${h['label']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(DateTime.tryParse('${h['created_at']}')?.toLocal().toString().substring(0, 16) ?? '', style: const TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.play_arrow_rounded, color: Ds.primary),
                onTap: () async {
                  try {
                    final lines = await repo.recallCart(h['id'] as String);
                    if (ctx.mounted) Navigator.pop(ctx, lines);
                  } catch (e) {
                    if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e')));
                    reload();
                  }
                },
              ))),
          ]),
        ),
      )),
    );

/// Asks for a name and parks the cart. Returns true when it was held.
Future<bool> holdCartDialog(BuildContext context, Repo repo, String tenantId, List<Map<String, dynamic>> lines, String suggested) async {
  final c = TextEditingController(text: suggested);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('علّق السلة'),
      content: TextField(controller: c, maxLength: 40, autofocus: true, decoration: const InputDecoration(labelText: 'اسم أو رقم للسلة')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () async {
            try {
              await repo.holdCart(tenantId, c.text.trim(), lines);
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (e) {
              if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e')));
            }
          },
          child: const Text('علّق'),
        ),
      ],
    ),
  );
  return ok == true;
}

String _m(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

/// Agreed prices per supplier and material, and the latest changes of material cost.
class SupplierDealsPage extends StatelessWidget {
  const SupplierDealsPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('اتفاقات الموردين')),
        body: Load<List<List<Rec>>>(
          future: () async => [await repo.supplierDeals(tenantId), await repo.costChanges(tenantId)],
          builder: (c, data, reload) {
            final deals = data[0], changes = data[1];
            return ListView(padding: const EdgeInsets.all(12), children: [
              Align(alignment: AlignmentDirectional.centerStart, child: FilledButton.icon(
                onPressed: () async {
                  final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: c, builder: (_) => _DealSheet(repo: repo, tenantId: tenantId));
                  if (ok == true) reload();
                },
                icon: const Icon(Icons.add), label: const Text('اتفاق جديد'),
              )),
              const SizedBox(height: 8),
              if (deals.isEmpty) const Empty('مفيش اتفاقات لسه', icon: Icons.handshake_outlined),
              for (var i = 0; i < deals.length; i++)
                Reveal(index: i, child: Card(margin: const EdgeInsets.only(bottom: 8), child: Material(color: Colors.transparent, child: ListTile(
                  title: Text('${(deals[i]['raw_materials'] as Map?)?['name'] ?? ''} • ${_m(deals[i]['unit_price'] as num)} ج', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${(deals[i]['suppliers'] as Map?)?['name'] ?? ''}${deals[i]['valid_to'] == null ? '' : ' • لحد ${'${deals[i]['valid_to']}'.substring(0, 10)}'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    tooltip: 'حذف',
                    icon: const Icon(Icons.delete_outline, color: Ds.danger),
                    onPressed: () => guarded(c, () => repo.removeSupplierDeal(deals[i]['id'] as String), reload),
                  ),
                )))),
              const Padding(padding: EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text('تغيّر التكلفة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
              if (changes.isEmpty) const Text('لسه مفيش تغيير متسجل', style: TextStyle(color: Ds.muted)),
              for (final ch in changes)
                ListTile(
                  dense: true,
                  title: Text('${(ch['raw_materials'] as Map?)?['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${ch['changed_at']}'.substring(0, 10)),
                  trailing: Text(ch['old_cost'] == null ? _m(ch['new_cost'] as num) : '${_m(ch['old_cost'] as num)} ← ${_m(ch['new_cost'] as num)}', style: TextStyle(fontWeight: FontWeight.w700, color: ch['old_cost'] != null && (ch['new_cost'] as num) > (ch['old_cost'] as num) ? Ds.danger : Ds.ink)),
                ),
            ]);
          },
        ),
      );
}

class _DealSheet extends StatefulWidget {
  const _DealSheet({required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  State<_DealSheet> createState() => _DealSheetState();
}

class _DealSheetState extends State<_DealSheet> {
  String? supplier, material;
  final price = TextEditingController(), note = TextEditingController();
  DateTime? to;
  bool busy = false;

  @override
  Widget build(BuildContext context) => SafeArea(child: Padding(
        padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: Load<List<List<Rec>>>(
          future: () async => [await widget.repo.suppliers(widget.tenantId), await widget.repo.materials(widget.tenantId)],
          builder: (c, d, _) {
            final p = num.tryParse(price.text.trim());
            final ok = supplier != null && material != null && p != null && p > 0;
            return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('اتفاق جديد', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(isExpanded: true, initialValue: supplier, decoration: const InputDecoration(labelText: 'المورد'), items: [for (final s in d[0]) DropdownMenuItem(value: s['id'] as String, child: Text('${s['name']}', overflow: TextOverflow.ellipsis))], onChanged: (v) => setState(() => supplier = v)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(isExpanded: true, initialValue: material, decoration: const InputDecoration(labelText: 'الخامة'), items: [for (final m in d[1]) DropdownMenuItem(value: m['id'] as String, child: Text('${m['name']}', overflow: TextOverflow.ellipsis))], onChanged: (v) => setState(() => material = v)),
              TextField(controller: price, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'سعر الوحدة (ج)')),
              OutlinedButton.icon(
                onPressed: () async {
                  final now = DateTime.now();
                  final x = await showDatePicker(context: context, initialDate: to ?? now.add(const Duration(days: 30)), firstDate: now, lastDate: now.add(const Duration(days: 1500)));
                  if (x != null) setState(() => to = x);
                },
                icon: const Icon(Icons.event_outlined), label: Text(to == null ? 'ساري لحد (اختياري)' : '${to!.year}-${to!.month.toString().padLeft(2, '0')}-${to!.day.toString().padLeft(2, '0')}'),
              ),
              TextField(controller: note, maxLength: 150, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
              const SizedBox(height: 8),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: !ok || busy ? null : () async {
                  setState(() => busy = true);
                  await guarded(context, () => widget.repo.saveSupplierDeal(null, supplier!, material!, p, null, to, note.text.trim().isEmpty ? null : note.text.trim()), () { if (mounted) Navigator.pop(context, true); });
                  if (mounted) setState(() => busy = false);
                },
                child: const Text('احفظ'),
              ),
            ]));
          },
        ),
      ));
}
