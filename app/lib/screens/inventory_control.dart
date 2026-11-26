import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../features.dart';
import '../logic/cart.dart';
import '../logic/catalog.dart';
import '../theme.dart';
import 'common.dart';

String _key() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

num? _num(String s) => num.tryParse(s.trim().replaceAll(',', '.'));

/// Owner / manager: stocktake, purchase orders, supplier balances and wastage.
/// A tab shows only when its feature is on. Everything moves stock through the one ledger.
class InventoryControlPage extends StatelessWidget {
  const InventoryControlPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) {
    final f = Features.of(context);
    final tabs = <(String, Widget)>[
      if (f.on('stocktake')) ('الجرد', _Stocktake(repo: repo, tenantId: tenantId)),
      if (f.on('purchase_orders')) ('أوامر الشراء', _Orders(repo: repo, tenantId: tenantId)),
      if (f.on('supplier_ledger')) ('الموردين', _Suppliers(repo: repo, tenantId: tenantId)),
      if (f.on('wastage')) ('الهالك', _Waste(repo: repo, tenantId: tenantId)),
    ];
    if (tabs.isEmpty) {
      return Scaffold(appBar: AppBar(title: const Text('مراقبة المخزون')), body: const Empty('كل ميزات المخزون مقفولة من إعدادات المميزات'));
    }
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مراقبة المخزون'),
          bottom: TabBar(isScrollable: tabs.length > 2, tabs: [for (final t in tabs) Tab(text: t.$1)]),
        ),
        body: TabBarView(children: [for (final t in tabs) t.$2]),
      ),
    );
  }
}

Future<String?> _ask(BuildContext c, String title, {String hint = 'الكمية', bool text = false}) {
  final ctl = TextEditingController();
  return showDialog<String>(
    context: c,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: TextField(controller: ctl, autofocus: true, keyboardType: text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('تأكيد')),
      ],
    ),
  );
}

// ---------- stocktake ----------
class _Stocktake extends StatefulWidget {
  const _Stocktake({required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  State<_Stocktake> createState() => _StocktakeState();
}

class _StocktakeState extends State<_Stocktake> {
  final counts = <String, num>{};
  String? sessionKey;
  bool busy = false;

  Future<void> _post(List<Rec> mats) async {
    if (counts.isEmpty || busy) return;
    setState(() => busy = true);
    await guarded(context, () async {
      final sid = await widget.repo.startStocktake(widget.tenantId, sessionKey ??= _key());
      for (final e in counts.entries) { await widget.repo.setStocktakeCount(sid, e.key, e.value); }
      final r = await widget.repo.postStocktake(sid);
      if (!mounted) return;
      showSuccessCheck(context, label: 'اتسجل الجرد: ${r['adjusted']} صنف اتعدّل');
      counts.clear();
      sessionKey = null;
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Load<List<Rec>>(
        future: () => widget.repo.materials(widget.tenantId),
        live: () => widget.repo.changes(['raw_materials']),
        builder: (c, mats, reload) => Column(children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text('اضغط على الصنف واكتب الكمية اللي عدّيتها فعلًا. الفرق بيتسجل في حركة مخزون واحدة لكل صنف.', style: TextStyle(color: Ds.muted))),
          Expanded(
            child: ListView(padding: const EdgeInsets.all(12), children: [
              if (mats.isEmpty) const Empty('لسه مفيش مواد خام'),
              for (var i = 0; i < mats.length; i++)
                Reveal(index: i, child: Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text('${mats[i]['name']}'),
                    subtitle: Text('الرصيد: ${stockText(mats[i]['stock'] as num, mats[i]['unit'] as String)}'),
                    trailing: counts.containsKey(mats[i]['id'])
                        ? Text(qtyText(counts[mats[i]['id']]!), style: const TextStyle(fontWeight: FontWeight.w700))
                        : const Icon(Icons.edit_outlined),
                    onTap: () async {
                      final v = await _ask(c, 'عدّ ${mats[i]['name']}', hint: 'الكمية بوحدة ${unitNames[mats[i]['unit']] ?? ''}');
                      final n = v == null ? null : _num(v);
                      if (n != null && n >= 0) setState(() => counts[mats[i]['id'] as String] = n);
                    },
                  ),
                )),
            ]),
          ),
          SafeArea(child: Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(width: double.infinity, child: FilledButton(
              onPressed: counts.isEmpty || busy ? null : () => _post(mats),
              child: Text(counts.isEmpty ? 'اختار أصناف للجرد' : 'تسجيل الجرد (${counts.length})'),
            )),
          )),
        ]),
      );
}

// ---------- purchase orders ----------
class _OData {
  const _OData(this.orders, this.mats, this.sups);
  final List<Rec> orders, mats, sups;
}

class _Orders extends StatelessWidget {
  const _Orders({required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  Future<_OData> _fetch() async => _OData(await repo.purchaseOrders(tenantId), await repo.materials(tenantId), await repo.suppliers(tenantId));

  static const _status = {'ordered': 'مطلوب', 'received': 'اتستلم', 'cancelled': 'ملغي'};

  @override
  Widget build(BuildContext context) => Load<_OData>(
        future: _fetch,
        live: () => repo.changes(['purchase_orders']),
        builder: (c, d, reload) {
          final names = {for (final m in d.mats) m['id'] as String: m['name']};
          final sup = {for (final s in d.sups) s['id'] as String: s['name']};
          return ListView(padding: const EdgeInsets.all(12), children: [
            FilledButton.icon(
              onPressed: () async {
                final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: c, builder: (_) => _NewOrder(repo: repo, tenantId: tenantId, mats: d.mats, sups: d.sups));
                if (ok == true) reload();
              },
              icon: const Icon(Icons.add),
              label: const Text('أمر شراء جديد'),
            ),
            const SizedBox(height: 8),
            if (d.orders.isEmpty) const Empty('لسه مفيش أوامر شراء', icon: Icons.receipt_long_outlined),
            for (var i = 0; i < d.orders.length; i++)
              Reveal(index: i, child: Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${sup[d.orders[i]['supplier_id']] ?? 'بدون مورد'}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      Text(_status[d.orders[i]['status']] ?? '', style: const TextStyle(color: Ds.muted)),
                    ]),
                    const SizedBox(height: 4),
                    for (final l in (d.orders[i]['purchase_order_items'] as List))
                      Text('${names[l['raw_material_id']] ?? ''}: ${qtyText(l['qty'] as num)}'),
                    if (d.orders[i]['status'] == 'ordered') Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(spacing: 8, children: [
                        FilledButton(
                          onPressed: () => guarded(c, () async { await repo.receivePurchaseOrder(d.orders[i]['id'] as String); if (c.mounted) showSuccessCheck(c, label: 'تم الاستلام'); }, reload),
                          child: const Text('استلام الأمر'),
                        ),
                        OutlinedButton(onPressed: () => guarded(c, () => repo.cancelPurchaseOrder(d.orders[i]['id'] as String), reload), child: const Text('إلغاء')),
                      ]),
                    ),
                  ]),
                ),
              )),
          ]);
        },
      );
}

class _NewOrder extends StatefulWidget {
  const _NewOrder({required this.repo, required this.tenantId, required this.mats, required this.sups});
  final Repo repo;
  final String tenantId;
  final List<Rec> mats, sups;
  @override
  State<_NewOrder> createState() => _NewOrderState();
}

class _NewOrderState extends State<_NewOrder> {
  String? supplier;
  final lines = <({String? mat, TextEditingController qty, TextEditingController est})>[];
  String? attempt;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _add();
  }

  void _add() => lines.add((mat: null, qty: TextEditingController(), est: TextEditingController()));

  @override
  void dispose() {
    for (final l in lines) { l.qty.dispose(); l.est.dispose(); }
    super.dispose();
  }

  Future<void> _save() async {
    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final l in lines) {
      final q = _num(l.qty.text);
      if (l.mat == null || q == null || q <= 0 || !seen.add(l.mat!)) { toast(context, 'اختار المادة وكمية صحيحة، من غير تكرار'); return; }
      out.add({'raw_material_id': l.mat, 'qty': q, 'est_total': _num(l.est.text) ?? 0});
    }
    setState(() => busy = true);
    await guarded(context, () async {
      await widget.repo.createPurchaseOrder(widget.tenantId, supplier, null, out, attempt ??= _key());
      if (mounted) Navigator.pop(context, true);
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('أمر شراء جديد', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            initialValue: supplier,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'المورد (اختياري)'),
            items: [const DropdownMenuItem(value: null, child: Text('بدون مورد')), for (final s in widget.sups) DropdownMenuItem(value: s['id'] as String, child: Text('${s['name']}'))],
            onChanged: (v) => setState(() => supplier = v),
          ),
          for (final l in lines) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(children: [
              DropdownButtonFormField<String>(
                initialValue: l.mat,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'المادة'),
                items: [for (final m in widget.mats) DropdownMenuItem(value: m['id'] as String, child: Text('${m['name']} (${unitNames[m['unit']] ?? ''})'))],
                onChanged: (v) => setState(() { final i = lines.indexOf(l); lines[i] = (mat: v, qty: l.qty, est: l.est); }),
              ),
              Row(children: [
                Expanded(child: TextField(controller: l.qty, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الكمية'))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: l.est, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'السعر المتوقع'))),
              ]),
            ]),
          ),
          TextButton.icon(onPressed: () => setState(_add), icon: const Icon(Icons.add), label: const Text('سطر تاني')),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: busy ? null : _save, child: const Text('حفظ الأمر'))),
        ])),
      );
}

// ---------- supplier balances ----------
class _Suppliers extends StatelessWidget {
  const _Suppliers({required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Load<List<Rec>>(
        future: () => repo.supplierBalances(tenantId),
        live: () => repo.changes(['purchases']),
        builder: (c, rows, reload) => ListView(padding: const EdgeInsets.all(12), children: [
          const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('المستحق = إجمالي مشتريات المورد ناقص اللي اتدفع له.', style: TextStyle(color: Ds.muted))),
          if (rows.isEmpty) const Empty('لسه مفيش موردين', icon: Icons.local_shipping_outlined),
          for (var i = 0; i < rows.length; i++)
            Reveal(index: i, child: Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text('${rows[i]['name']}'),
                subtitle: Text('مشتريات ${qtyText(rows[i]['purchased'] as num)} · مدفوع ${qtyText(rows[i]['paid'] as num)}'),
                trailing: Text('${money(rows[i]['balance'] as num)} ج', style: const TextStyle(fontWeight: FontWeight.w700)),
                onTap: () async {
                  final v = await _ask(c, 'دفعة لـ ${rows[i]['name']}', hint: 'المبلغ');
                  final n = v == null ? null : _num(v);
                  if (n == null || n <= 0 || !c.mounted) return;
                  await guarded(c, () async { await repo.paySupplier(tenantId, rows[i]['supplier_id'] as String, n, null, _key()); }, reload);
                },
              ),
            )),
        ]),
      );
}

// ---------- wastage ----------
class _WData {
  const _WData(this.report, this.mats);
  final List<Rec> report, mats;
}

class _Waste extends StatelessWidget {
  const _Waste({required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  Future<void> _record(BuildContext c, Rec m, VoidCallback reload) async {
    final q = await _ask(c, 'هالك ${m['name']}');
    final n = q == null ? null : _num(q);
    if (n == null || n <= 0 || !c.mounted) return;
    final why = await _ask(c, 'السبب', hint: 'مثلًا: وقع، اتلف، انتهت الصلاحية', text: true);
    if (why == null || why.trim().isEmpty || !c.mounted) return;
    await guarded(c, () async { await repo.recordWaste(m['id'] as String, n, why); }, reload);
  }

  @override
  Widget build(BuildContext context) => Load<_WData>(
        future: () async => _WData(await repo.wasteReport(tenantId), await repo.materials(tenantId)),
        live: () => repo.changes(['stock_movements']),
        builder: (c, d, reload) => ListView(padding: const EdgeInsets.all(12), children: [
          Text('سجّل هالك لصنف', style: Theme.of(c).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in d.mats) ActionChip(label: Text('${m['name']}'), onPressed: () => _record(c, m, reload)),
          ]),
          const SizedBox(height: 16),
          Text('إجمالي الهالك', style: Theme.of(c).textTheme.titleSmall),
          if (d.report.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('مفيش هالك متسجل', textAlign: TextAlign.center, style: TextStyle(color: Ds.muted))),
          for (final r in d.report)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: ListTile(
                title: Text('${r['name']}'),
                subtitle: Text(stockText(r['qty'] as num, r['unit'] as String)),
                trailing: Text('${money(r['cost'] as num)} ج'),
              ),
            ),
        ]),
      );
}
