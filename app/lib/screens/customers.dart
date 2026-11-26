import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../theme.dart';
import '../features.dart';
import 'credit.dart';
import 'common.dart';

/// Customers of the business: search, add, edit, see orders / spent / points. Owner or manager can adjust points.
class CustomersPage extends StatelessWidget {
  const CustomersPage({super.key, required this.repo, required this.tenantId, required this.canAdjustPoints});
  final Repo repo;
  final String tenantId;
  final bool canAdjustPoints;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('العملاء'), actions: [if (Features.of(context).on('credit')) IconButton(tooltip: 'كارت هدية جديد', icon: const Icon(Icons.card_giftcard_outlined), onPressed: () => topUpCredit(context, repo, tenantId))]),
        body: Load<List<Rec>>(
          future: () => repo.customers(tenantId),
          builder: (c, list, reload) => _List(repo: repo, tenantId: tenantId, list: list, reload: reload, canAdjustPoints: canAdjustPoints),
        ),
      );
}

class _List extends StatefulWidget {
  const _List({required this.repo, required this.tenantId, required this.list, required this.reload, required this.canAdjustPoints});
  final Repo repo;
  final String tenantId;
  final List<Rec> list;
  final VoidCallback reload;
  final bool canAdjustPoints;
  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final t = q.trim();
    final shown = widget.list.where((c) => t.isEmpty || '${c['name']} ${c['phone'] ?? ''}'.contains(t)).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
      Row(children: [
        Expanded(child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'ابحث بالاسم أو التليفون'))),
        const SizedBox(width: 10),
        FilledButton.icon(onPressed: () => _edit(context, null), icon: const Icon(Icons.person_add_alt_1), label: const Text('عميل')),
      ]),
      const SizedBox(height: 12),
      if (shown.isEmpty) Padding(padding: const EdgeInsets.only(top: 40), child: Empty(widget.list.isEmpty ? 'لسه مفيش عملاء. ضيف أول عميل' : 'مفيش نتيجة', icon: Icons.people_outline)),
      for (final c in shown)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
          child: Material(type: MaterialType.transparency, child: ListTile(
            title: Text('${c['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text((c['phone'] as String?) ?? 'بدون رقم', style: const TextStyle(color: Ds.muted)),
            trailing: const Icon(Icons.chevron_left, color: Ds.muted),
            onTap: () => _open(context, c),
          )),
        ),
    ]);
  }

  Future<void> _edit(BuildContext c, Rec? cur) async {
    final name = TextEditingController(text: (cur?['name'] as String?) ?? '');
    final phone = TextEditingController(text: (cur?['phone'] as String?) ?? '');
    final note = TextEditingController(text: (cur?['note'] as String?) ?? '');
    final ok = await showModalBottomSheet<bool>(
      context: c, isScrollControlled: true,
      builder: (ctx) => SafeArea(child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(cur == null ? 'عميل جديد' : 'تعديل العميل', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم')),
          const SizedBox(height: 12),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'التليفون (اختياري)')),
          const SizedBox(height: 12),
          TextField(controller: note, maxLength: 200, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
          const SizedBox(height: 8),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ]),
      )),
    );
    if (ok != true || !c.mounted) return;
    await guarded(c, () async { await widget.repo.saveCustomer(widget.tenantId, cur?['id'] as String?, name.text, phone.text, note.text.trim().isEmpty ? null : note.text.trim()); }, () { widget.reload(); if (c.mounted) toast(c, 'تم حفظ العميل'); });
  }

  Future<void> _open(BuildContext c, Rec cust) async {
    Rec? s;
    try { s = await widget.repo.customerSummary(cust['id'] as String); } catch (e) { if (c.mounted) toast(c, e is String ? e : 'تعذر التحميل'); return; }
    if (!c.mounted) return;
    var sum = s;
    await showModalBottomSheet<void>(
      context: c, isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${cust['name']}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          if (cust['phone'] != null) Text('${cust['phone']}', textAlign: TextAlign.center, style: const TextStyle(color: Ds.muted)),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _stat('الطلبات', '${sum['orders']}')),
            const SizedBox(width: 10),
            Expanded(child: _stat('إجمالي الشراء', '${money(sum['spent'] as num)} ج')),
            const SizedBox(width: 10),
            Expanded(child: _stat('النقاط', '${sum['points']}')),
          ]),
          if (cust['note'] != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text('${cust['note']}', style: const TextStyle(color: Ds.muted))),
          if (Features.of(c).on('credit')) FutureBuilder<Rec>(
            future: widget.repo.creditBalance(widget.tenantId, cust['id'] as String, null),
            builder: (_, snap) => Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [
              Expanded(child: Text(snap.hasData ? 'الرصيد ${money(snap.data!['balance'] as num)} ج' : 'الرصيد ...', style: const TextStyle(fontWeight: FontWeight.w700))),
              TextButton.icon(onPressed: () async { if (await topUpCredit(c, widget.repo, widget.tenantId, customerId: cust['id'] as String, customerName: '${cust['name']}')) set(() {}); }, icon: const Icon(Icons.add_card_outlined, size: 18), label: const Text('شحن رصيد')),
            ])),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () { Navigator.pop(ctx); _edit(c, cust); }, icon: const Icon(Icons.edit_outlined), label: const Text('تعديل'))),
            if (widget.canAdjustPoints) ...[
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton.icon(onPressed: () async {
                final r = await _points(ctx, cust);
                if (r != null) { try { sum = await widget.repo.customerSummary(cust['id'] as String); set(() {}); } catch (_) {} }
              }, icon: const Icon(Icons.stars_outlined), label: const Text('النقاط'))),
            ],
          ]),
        ]),
      ))),
    );
  }

  Widget _stat(String l, String v) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(color: Ds.bg, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, child: Text(l, style: const TextStyle(color: Ds.muted, fontSize: 12))),
        ]),
      );

  Future<int?> _points(BuildContext c, Rec cust) async {
    final amt = TextEditingController();
    final why = TextEditingController(text: 'مكافأة');
    var add = true;
    final ok = await showModalBottomSheet<bool>(
      context: c, isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => SafeArea(child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('تعديل النقاط', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            ChoiceChip(label: const Text('إضافة'), selected: add, labelStyle: TextStyle(fontWeight: FontWeight.w600, color: add ? Colors.white : Ds.ink), onSelected: (_) => set(() => add = true)),
            ChoiceChip(label: const Text('خصم'), selected: !add, labelStyle: TextStyle(fontWeight: FontWeight.w600, color: !add ? Colors.white : Ds.ink), onSelected: (_) => set(() => add = false)),
          ]),
          const SizedBox(height: 12),
          TextField(controller: amt, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'عدد النقاط')),
          const SizedBox(height: 12),
          TextField(controller: why, maxLength: 100, decoration: const InputDecoration(labelText: 'السبب')),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد')),
        ]),
      ))),
    );
    final n = int.tryParse(amt.text.trim());
    if (ok != true || !c.mounted) return null;
    if (n == null || n <= 0 || why.text.trim().isEmpty) { toast(c, 'اكتب عدد نقاط صحيح وسبب'); return null; }
    int? res;
    await guarded(c, () async { res = await widget.repo.adjustLoyalty(cust['id'] as String, add ? n : -n, why.text.trim()); }, () { if (c.mounted) toast(c, 'تم تحديث النقاط'); });
    return res;
  }
}

/// Picks one customer (or none) for an order. Returns the chosen customer, or null when dismissed.
Future<Rec?> pickCustomer(BuildContext c, Repo repo, String tenantId) async {
  final list = await repo.customers(tenantId);
  if (!c.mounted) return null;
  return showModalBottomSheet<Rec>(
    context: c, isScrollControlled: true,
    builder: (ctx) => SafeArea(child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .7),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(padding: EdgeInsets.all(14), child: Text('اختار العميل', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
        if (list.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('مفيش عملاء لسه. ضيفهم من شاشة العملاء', style: TextStyle(color: Ds.muted))),
        Flexible(child: ListView(shrinkWrap: true, children: [
          for (final x in list) ListTile(title: Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text((x['phone'] as String?) ?? '', style: const TextStyle(color: Ds.muted)), onTap: () => Navigator.pop(ctx, x)),
        ])),
      ]),
    )),
  );
}
