import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../theme.dart';
import 'common.dart';

String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

String _qtyText(num q) => q == q.roundToDouble() ? q.toInt().toString() : q.toString();

/// Owner / manager: turn a product into a bundle (combo) of other products. Selling it takes its parts out of stock.
class BundlesPage extends StatelessWidget {
  const BundlesPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الباقات والكومبو')),
        body: Load<(List<Rec>, List<Rec>)>(
          future: () async => (await repo.menu(tenantId), await repo.bundleComponents(tenantId)),
          live: () => repo.changes(['menu_items', 'bundle_components']),
          builder: (c, data, reload) {
            final menu = data.$1, comps = data.$2;
            final bundleIds = comps.map((x) => x['bundle_item_id']).toSet();
            String nameOf(Object? id) => '${menu.where((m) => m['id'] == id).map((m) => m['name']).firstOrNull ?? ''}';
            return ListView(padding: const EdgeInsets.all(12), children: [
              const Notice('الباقة صنف عادي بسعره، ومعاه قائمة أجزاء. لما تتباع بيتخصم مخزون أجزائها. الباقة مينفعش تحتوي باقة تانية.'),
              if (menu.isEmpty) const Empty('ضيف منتجات الأول وبعدين اعمل منها باقة', icon: Icons.inventory_2_outlined),
              for (var i = 0; i < menu.length; i++)
                Reveal(index: i, child: Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: Colors.transparent,
                    child: ListTile(
                      title: Text('${menu[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: bundleIds.contains(menu[i]['id'])
                          ? Text(comps.where((x) => x['bundle_item_id'] == menu[i]['id']).map((x) => '${_qtyText(x['qty'] as num)} × ${nameOf(x['component_item_id'])}').join('، '), maxLines: 2, overflow: TextOverflow.ellipsis)
                          : const Text('صنف عادي'),
                      trailing: bundleIds.contains(menu[i]['id']) ? const Icon(Icons.layers_outlined) : const Icon(Icons.chevron_left),
                      onTap: () async {
                        final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: c, builder: (_) => _EditBundle(repo: repo, item: menu[i], menu: menu, comps: comps));
                        if (ok == true) reload();
                      },
                    ),
                  ),
                )),
            ]);
          },
        ),
      );
}

class _EditBundle extends StatefulWidget {
  const _EditBundle({required this.repo, required this.item, required this.menu, required this.comps});
  final Repo repo;
  final Rec item;
  final List<Rec> menu, comps;
  @override
  State<_EditBundle> createState() => _EditBundleState();
}

class _EditBundleState extends State<_EditBundle> {
  late final Map<String, num> qty = {for (final x in widget.comps.where((x) => x['bundle_item_id'] == widget.item['id'])) x['component_item_id'] as String: x['qty'] as num};
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final others = widget.menu.where((m) => m['id'] != widget.item['id'] && !widget.comps.any((x) => x['bundle_item_id'] == m['id'])).toList();
    return SafeArea(child: Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('أجزاء «${widget.item['name']}»', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('اختار الأصناف اللي بتتخصم مع كل بيعة. سيب الكل فاضي لو الصنف عادي.', textAlign: TextAlign.center, style: TextStyle(color: Ds.muted, fontSize: 12.5)),
        const SizedBox(height: 8),
        Flexible(child: ListView(shrinkWrap: true, children: [
          for (final m in others)
            Row(children: [
              Expanded(child: Text('${m['name']}', maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (qty.containsKey(m['id'])) ...[
                IconButton(tooltip: 'أقل', onPressed: () => setState(() { final q = qty[m['id']]! - 1; if (q <= 0) { qty.remove(m['id']); } else { qty[m['id'] as String] = q; } }), icon: const Icon(Icons.remove_circle_outline)),
                Text(_qtyText(qty[m['id']]!), style: const TextStyle(fontWeight: FontWeight.w700)),
                IconButton(tooltip: 'أكتر', onPressed: qty[m['id']]! >= 99 ? null : () => setState(() => qty[m['id'] as String] = qty[m['id']]! + 1), icon: const Icon(Icons.add_circle_outline)),
              ] else
                TextButton(onPressed: () => setState(() => qty[m['id'] as String] = 1), child: const Text('ضيف')),
            ]),
        ])),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: busy ? null : () async {
            setState(() => busy = true);
            await guarded(context, () => widget.repo.setBundle(widget.item['id'] as String, [for (final e in qty.entries) {'item_id': e.key, 'qty': e.value}]), () { if (mounted) Navigator.pop(context, true); });
            if (mounted) setState(() => busy = false);
          },
          child: const Text('حفظ'),
        ),
      ]),
    ));
  }
}

/// Owner / manager: take items back from a paid order and, in the same step, open a new sale linked to it.
class ExchangeSheet extends StatefulWidget {
  const ExchangeSheet({super.key, required this.repo, required this.tenantId, required this.order, required this.lines, required this.menu});
  final Repo repo;
  final String tenantId;
  final Rec order;
  final List<Rec> lines, menu;
  @override
  State<ExchangeSheet> createState() => _ExchangeSheetState();
}

class _ExchangeSheetState extends State<ExchangeSheet> {
  final ret = <String, int>{};
  final add = <String, int>{};
  late String method = (widget.order['payment_method'] as String?) == 'card' ? 'card' : 'cash';
  bool restock = false, busy = false;
  final key = _uuid();

  Widget _stepper(int v, VoidCallback less, VoidCallback more, bool canMore) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(tooltip: 'أقل', visualDensity: VisualDensity.compact, onPressed: v == 0 ? null : less, icon: const Icon(Icons.remove_circle_outline)),
        SizedBox(width: 22, child: Text('$v', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700))),
        IconButton(tooltip: 'أكتر', visualDensity: VisualDensity.compact, onPressed: canMore ? more : null, icon: const Icon(Icons.add_circle_outline)),
      ]);

  @override
  Widget build(BuildContext context) {
    final retTotal = ret.entries.fold<num>(0, (a, e) => a + (widget.lines.firstWhere((l) => l['id'] == e.key)['unit_price'] as num) * e.value);
    final newTotal = add.entries.fold<num>(0, (a, e) => a + (widget.menu.firstWhere((m) => m['id'] == e.key)['price'] as num) * e.value);
    final active = widget.menu.where((m) => m['active'] == true).toList();
    Widget chip(String l, bool on, VoidCallback fn) => ChoiceChip(label: Text(l), selected: on, labelStyle: TextStyle(fontWeight: FontWeight.w600, color: on ? Colors.white : Ds.ink), onSelected: (_) => fn());
    return SafeArea(child: Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('تبديل في الطلب رقم ${widget.order['number']}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Flexible(child: ListView(shrinkWrap: true, children: [
          const Text('راجع من الطلب', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final l in widget.lines)
            Row(children: [
              Expanded(child: Text('${l['name']} • ${money(l['unit_price'] as num)} ج${(l['returned'] as int) > 0 ? ' (اترجّع ${l['returned']})' : ''}', maxLines: 2, overflow: TextOverflow.ellipsis)),
              _stepper(ret[l['id']] ?? 0,
                  () => setState(() { final q = ret[l['id']]! - 1; if (q == 0) { ret.remove(l['id']); } else { ret[l['id'] as String] = q; } }),
                  () => setState(() => ret[l['id'] as String] = (ret[l['id']] ?? 0) + 1),
                  (ret[l['id']] ?? 0) + (l['returned'] as int) < (l['qty'] as int)),
            ]),
          const Divider(height: 24),
          const Text('الصنف الجديد (اختياري)', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final m in active)
            Row(children: [
              Expanded(child: Text('${m['name']} • ${money(m['price'] as num)} ج', maxLines: 1, overflow: TextOverflow.ellipsis)),
              _stepper(add[m['id']] ?? 0,
                  () => setState(() { final q = add[m['id']]! - 1; if (q == 0) { add.remove(m['id']); } else { add[m['id'] as String] = q; } }),
                  () => setState(() => add[m['id'] as String] = (add[m['id']] ?? 0) + 1),
                  (add[m['id']] ?? 0) < 99),
            ]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [chip('الفلوس نقدًا', method == 'cash', () => setState(() => method = 'cash')), chip('الفلوس بطاقة', method == 'card', () => setState(() => method = 'card'))]),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('رجّع المخزون', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: const Text('للسلع اللي رجعت سليمة'), value: restock, onChanged: (v) => setState(() => restock = v)),
        ])),
        Text('المرتجع ${money(retTotal)} ج • الجديد ${money(newTotal)} ج', textAlign: TextAlign.center, style: const TextStyle(color: Ds.muted)),
        const Text('الفلوس المرتجعة بتتحسب من اللي اتدفع فعلًا في الطلب. الصنف الجديد بيتدفع من شاشة الطلبات.', textAlign: TextAlign.center, style: TextStyle(color: Ds.muted, fontSize: 12)),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: ret.isEmpty || busy ? null : () async {
            setState(() => busy = true);
            await guarded(context, () async {
              await widget.repo.exchangeOrder(widget.order['id'] as String, [for (final e in ret.entries) {'order_item_id': e.key, 'qty': e.value}], [for (final e in add.entries) {'menu_item_id': e.key, 'qty': e.value}], method, restock, key);
            }, () { if (mounted) Navigator.pop(context, true); });
            if (mounted) setState(() => busy = false);
          },
          child: const Text('تأكيد التبديل'),
        ),
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('رجوع')),
      ]),
    ));
  }
}

/// Owner / manager: stock that went below zero because an offline order was accepted anyway. Review, then mark as checked.
class ShortfallsPage extends StatelessWidget {
  const ShortfallsPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('مخزون ناقص من طلبات أوفلاين')),
        body: Load<List<Rec>>(
          future: () => repo.openShortfalls(tenantId),
          live: () => repo.changes(['stock_shortfalls']),
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.all(12), children: [
            const Notice('الطلبات دي اتقبلت وإنت أوفلاين. المخزون نزل تحت الصفر. عدّ الرصيد الفعلي وسجّله من الجرد، وبعدين علّم الصف إنه اتراجع.'),
            if (rows.isEmpty) const Empty('مفيش مخزون ناقص للمراجعة', icon: Icons.check_circle_outline),
            for (var i = 0; i < rows.length; i++)
              Reveal(index: i, child: Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text('${rows[i]['material']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('طلب رقم ${rows[i]['order_number']} • المطلوب ${_qtyText(rows[i]['needed'] as num)} ${rows[i]['unit']} والموجود ${_qtyText(rows[i]['had'] as num)}'),
                  trailing: TextButton(onPressed: () => guarded(c, () => repo.resolveShortfall(rows[i]['id'] as String), reload), child: const Text('اتراجع')),
                ),
              )),
          ]),
        ),
      );
}
