import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../logic/catalog.dart';
import '../logic/costing.dart';
import '../theme.dart';
import 'common.dart';

/// Owner / manager: purchase history and a form that receives several materials at once.
/// Receiving adds stock and updates each material's moving average cost.
class PurchasesPage extends StatelessWidget {
  const PurchasesPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المشتريات')),
        body: _History(repo: repo, tenantId: tenantId),
      );
}

class _HistData {
  const _HistData(this.purchases, this.mats);
  final List<Rec> purchases, mats;
}

class _History extends StatelessWidget {
  const _History({required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  Future<_HistData> _fetch() async => _HistData(await repo.purchases(tenantId), await repo.materials(tenantId));

  @override
  Widget build(BuildContext context) => Load<_HistData>(
        future: _fetch,
        live: () => repo.changes(['purchases']),
        builder: (c, d, reload) {
          final names = {for (final m in d.mats) m['id'] as String: m};
          return ListView(padding: const EdgeInsets.all(12), children: [
            FilledButton.icon(
              onPressed: () async {
                final ok = await Navigator.of(c).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => PurchaseForm(repo: repo, tenantId: tenantId, mats: d.mats.where((m) => m['active'] == true).toList())));
                if (ok == true) reload();
              },
              icon: const Icon(Icons.add_shopping_cart_outlined),
              label: const Text('استلام مشتريات جديدة'),
            ),
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('كل استلام بيزوّد الرصيد وبيحدّث متوسط تكلفة المادة. الأسعار القديمة والطلبات اللي اتحسبت قبل كده مبتتغيرش.', style: TextStyle(color: Ds.muted, fontSize: 12))),
            if (d.purchases.isEmpty) const Empty('لسه مفيش مشتريات. سجّل أول استلام عشان تتحسب تكلفة المنتجات.', icon: Icons.local_shipping_outlined),
            for (var i = 0; i < d.purchases.length; i++)
              Reveal(index: i, child: _PurchaseCard(p: d.purchases[i], names: names)),
          ]);
        },
      );
}

class _PurchaseCard extends StatelessWidget {
  const _PurchaseCard({required this.p, required this.names});
  final Rec p;
  final Map<String, Rec> names;
  @override
  Widget build(BuildContext context) {
    final items = (p['purchase_items'] as List? ?? const []).cast<Map>();
    final sup = (p['supplier'] ?? '').toString();
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Mono(sup.isEmpty ? 'م' : sup),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(sup.isEmpty ? 'مشتريات' : sup, style: const TextStyle(fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(_day('${p['purchased_on']}'), style: const TextStyle(color: Ds.muted, fontSize: 12)),
            ])),
            Text('${money(p['total'] as num)} ج', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ]),
          const SizedBox(height: 8),
          for (final i in items)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(children: [
                Expanded(child: Text('${names[i['raw_material_id']]?['name'] ?? 'مادة'}  •  ${stockText(i['qty'] as num, '${names[i['raw_material_id']]?['unit'] ?? 'piece'}')}', style: const TextStyle(fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text('${money(i['line_total'] as num)} ج', style: const TextStyle(color: Ds.muted, fontSize: 13)),
              ]),
            ),
        ]),
      ),
    );
  }

  static String _day(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? '' : '${d.day}/${d.month}/${d.year}';
  }
}

class _PLine {
  _PLine({this.materialId});
  String? materialId;
  bool big = true;
  final qty = TextEditingController();
  final total = TextEditingController();
  void dispose() { qty.dispose(); total.dispose(); }
}

num? _n(String s) => num.tryParse(s.trim().replaceAll(',', '.'));

class PurchaseForm extends StatefulWidget {
  const PurchaseForm({super.key, required this.repo, required this.tenantId, required this.mats, this.firstMaterialId});
  final Repo repo;
  final String tenantId;
  final List<Rec> mats;
  final String? firstMaterialId;
  @override
  State<PurchaseForm> createState() => _PurchaseFormState();
}

class _PurchaseFormState extends State<PurchaseForm> {
  final supplier = TextEditingController();
  List<Rec> known = const [];
  @override
  void initState() { super.initState(); widget.repo.suppliers(widget.tenantId).then((v) { if (mounted) setState(() => known = v); }).catchError((_) {}); }
  late final List<_PLine> lines = [_PLine(materialId: widget.firstMaterialId)];
  bool busy = false;
  String? attemptKey;

  static String _newKey() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Rec? _mat(String? id) {
    for (final m in widget.mats) { if (m['id'] == id) return m; }
    return null;
  }

  num _baseQty(_PLine l) {
    final q = _n(l.qty.text);
    final m = _mat(l.materialId);
    if (q == null || m == null) return 0;
    return m['unit'] != 'piece' && l.big ? q * 1000 : q;
  }

  num get grand => lines.fold<num>(0, (a, l) => a + (_n(l.total.text) ?? 0));

  @override
  void dispose() {
    supplier.dispose();
    for (final l in lines) { l.dispose(); }
    super.dispose();
  }

  String? _validate() {
    final seen = <String>{};
    for (final l in lines) {
      if (l.materialId == null) return 'اختار المادة في كل سطر';
      if (!seen.add(l.materialId!)) return 'المادة متكررة، اجمعها في سطر واحد';
      if (_baseQty(l) <= 0) return 'اكتب كمية أكبر من صفر';
      final t = _n(l.total.text);
      if (t == null || t < 0) return 'اكتب إجمالي السعر لكل سطر';
    }
    return null;
  }

  Future<void> _submit() async {
    final err = _validate();
    if (err != null) { toast(context, err); return; }
    setState(() => busy = true);
    try {
      final key = attemptKey ??= _newKey();
      final sname = supplier.text.trim();
      String? sid;
      if (sname.isNotEmpty) {
        final hit = known.where((k) => k['name'] == sname);
        sid = hit.isNotEmpty ? hit.first['id'] as String : await widget.repo.saveSupplier(widget.tenantId, sname);
      }
      await widget.repo.receivePurchase(widget.tenantId, sname.isEmpty ? null : sname, null, [
        for (final l in lines) {'raw_material_id': l.materialId, 'qty': _baseQty(l), 'line_total': _n(l.total.text)},
      ], key, supplierId: sid);
      if (!mounted) return;
      showSuccessCheck(context, label: 'تم استلام المشتريات');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) { toast(context, e is String ? e : 'تعذر تسجيل المشتريات'); setState(() => busy = false); }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('استلام مشتريات'), leading: IconButton(icon: const Icon(Icons.close), onPressed: busy ? null : () => Navigator.pop(context))),
        body: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(12), children: [
              TextField(controller: supplier, maxLength: 80, decoration: const InputDecoration(labelText: 'اسم المورد (اختياري)', counterText: '', prefixIcon: Icon(Icons.storefront_outlined))),
              if (known.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Wrap(spacing: 6, runSpacing: 4, children: [for (final k in known) ActionChip(label: Text('${k['name']}'), onPressed: () => setState(() => supplier.text = '${k['name']}'))])),
              const SizedBox(height: 8),
              for (var i = 0; i < lines.length; i++) _lineCard(i),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: lines.length >= 40 ? null : () => setState(() => lines.add(_PLine())),
                icon: const Icon(Icons.add),
                label: const Text('إضافة صنف'),
              ),
            ]),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: const BoxDecoration(color: Ds.card, border: Border(top: BorderSide(color: Ds.line))),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  const Text('الإجمالي', style: TextStyle(color: Ds.muted, fontSize: 12)),
                  AnimatedMoney(grand, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800), fmt: (v) => '${money(v)} ج'),
                ])),
                FilledButton(
                  onPressed: busy ? null : _submit,
                  child: AnimatedSwitcher(
                    duration: Ds.fast,
                    child: busy
                        ? const SizedBox(key: ValueKey('b'), width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                        : const Text('تسجيل الاستلام', key: ValueKey('t')),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      );

  Widget _lineCard(int i) {
    final l = lines[i];
    final m = _mat(l.materialId);
    final unit = (m?['unit'] ?? 'piece') as String;
    final q = _baseQty(l), t = _n(l.total.text);
    String? unitPrice;
    if (m != null && q > 0 && t != null) unitPrice = '${money(displayCost(unit, t / q))} ج / ${displayCostUnit(unit)}';
    return Reveal(
      key: ObjectKey(l),
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: l.materialId,
                  decoration: const InputDecoration(labelText: 'المادة'),
                  items: [for (final x in widget.mats) DropdownMenuItem(value: x['id'] as String, child: Text('${x['name']}', overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setState(() => l.materialId = v),
                ),
              ),
              if (lines.length > 1)
                IconButton(onPressed: () => setState(() { lines.removeAt(i).dispose(); }), icon: const Icon(Icons.delete_outline), tooltip: 'حذف السطر'),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: TextField(controller: l.qty, onChanged: (_) => setState(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الكمية'))),
              const SizedBox(width: 8),
              if (unit == 'piece')
                const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('قطعة'))
              else
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [ButtonSegment(value: true, label: Text(unit == 'g' ? 'كجم' : 'لتر')), ButtonSegment(value: false, label: Text(unit == 'g' ? 'جرام' : 'مللي'))],
                  selected: {l.big},
                  onSelectionChanged: (v) => setState(() => l.big = v.first),
                ),
            ]),
            const SizedBox(height: 8),
            TextField(controller: l.total, onChanged: (_) => setState(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'إجمالي السعر', suffixText: 'ج')),
            AnimatedSize(
              duration: Ds.fast,
              child: unitPrice == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 8), child: Text('= $unitPrice', style: const TextStyle(color: Ds.primary, fontWeight: FontWeight.w600, fontSize: 13))),
            ),
          ]),
        ),
      ),
    );
  }
}
