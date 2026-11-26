import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../theme.dart';
import 'common.dart';
import '../features.dart';
import 'pin.dart';
import 'retail_pack.dart';

/// Money in and out for the day, from payments and refunds.
class MoneyFlowCard extends StatelessWidget {
  const MoneyFlowCard({super.key, required this.v});
  final Rec v;
  @override
  Widget build(BuildContext context) {
    Widget row(String l, num x, {Color? c}) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Expanded(child: Text(l, style: const TextStyle(color: Ds.muted))),
            Text('${money(x)} ج', style: TextStyle(fontWeight: FontWeight.w700, color: c ?? Ds.ink)),
          ]),
        );
    final out = (v['cash_out'] as num) + (v['card_out'] as num);
    final inn = (v['cash_in'] as num) + (v['card_in'] as num);
    return Container(
      margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('حركة النقدية', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        row('داخل (نقدي + بطاقة)', inn),
        row('مرتجعات (${v['refund_count']})', out, c: out > 0 ? Ds.danger : null),
        row('خصومات', v['discounts'] as num),
        if ((v['tax'] as num) > 0) row('ضريبة محصّلة', v['tax'] as num),
        const Divider(height: 22),
        row('الصافي', inn - out),
      ]),
    );
  }
}

/// Owner / manager: discount limit for cashiers and tax.
Future<void> showSalesSettings(BuildContext c, Repo repo, String tenantId) async {
  final cur = await repo.salesSettings(tenantId);
  if (!c.mounted) return;
  final cap = TextEditingController(text: '${cur['cashier_discount_cap']}');
  final tax = TextEditingController(text: '${cur['tax_rate']}');
  var incl = cur['tax_inclusive'] as bool;
  await showModalBottomSheet<void>(
    context: c, isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) => SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('إعدادات المبيعات', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          TextField(controller: cap, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'أقصى خصم للكاشير (%)')),
          const SizedBox(height: 12),
          TextField(controller: tax, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'نسبة الضريبة (%)، صفر = بدون ضريبة')),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('الضريبة مشمولة في السعر', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(incl ? 'السعر المعروض هو اللي بيدفعه العميل' : 'الضريبة بتتضاف فوق السعر', style: const TextStyle(color: Ds.muted)), value: incl, onChanged: (v) => set(() => incl = v)),
          const SizedBox(height: 8),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), onPressed: () async {
            final a = num.tryParse(cap.text.trim()), b = num.tryParse(tax.text.trim());
            if (a == null || b == null) { toast(ctx, 'اكتب أرقام صحيحة'); return; }
            await guarded(ctx, () => repo.saveSalesSettings(tenantId, a, b, incl), () { Navigator.pop(ctx); if (c.mounted) showSuccessCheck(c, label: 'تم الحفظ'); });
          }, child: const Text('حفظ')),
        ]),
      ),
    )),
  );
}

/// Refund a paid order (owner / manager). Restock puts the sold stock back and needs a full refund.
class RefundPage extends StatefulWidget {
  const RefundPage({super.key, required this.repo, required this.tenantId, this.viaApproval = false});
  final Repo repo;
  final String tenantId;
  /// Cashier path: each refund needs a manager's PIN.
  final bool viaApproval;
  @override
  State<RefundPage> createState() => _RefundPageState();
}

class _RefundPageState extends State<RefundPage> {
  late Future<List<Rec>> f = widget.repo.paidOrders(widget.tenantId);
  void _reload() => setState(() { f = widget.repo.paidOrders(widget.tenantId); });

  Future<void> _refund(Rec o) async {
    final due = o['due'] as num, done = (o['refunded_total'] as num?) ?? 0, left = due - done;
    var method = (o['payment_method'] as String?) ?? 'cash';
    var restock = false;
    var reason = 'عيب في المنتج';
    final amt = TextEditingController(text: money(left).replaceAll(',', ''));
    final ok = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final a = num.tryParse(amt.text.trim());
        final full = a != null && (a - left).abs() < 0.005;
        if (!full && restock) restock = false;
        Widget chip(String l, bool on, VoidCallback fn) => ChoiceChip(label: Text(l), selected: on, labelStyle: TextStyle(fontWeight: FontWeight.w600, color: on ? Colors.white : Ds.ink), onSelected: (_) => fn());
        return SafeArea(child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('مرتجع الطلب رقم ${o['number']}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            Text('المتاح للإرجاع ${money(left)} ج', textAlign: TextAlign.center, style: const TextStyle(color: Ds.muted)),
            const SizedBox(height: 12),
            TextField(controller: amt, onChanged: (_) => set(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'المبلغ')),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [chip('نقدًا', method == 'cash', () => set(() => method = 'cash')), chip('بطاقة', method == 'card', () => set(() => method = 'card'))]),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final r in const ['عيب في المنتج', 'غلط في الطلب', 'العميل غيّر رأيه', 'تعويض']) chip(r, reason == r, () => set(() => reason = r))]),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('رجّع المخزون', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(full ? 'الأكل المتحضّر غالبًا مبيتردش. السلع بتتردّ.' : 'متاح مع مرتجع كامل بس', style: const TextStyle(color: Ds.muted)), value: restock, onChanged: full ? (v) => set(() => restock = v) : null),
            const SizedBox(height: 8),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: Ds.danger), onPressed: a != null && a > 0 && a <= left ? () => Navigator.pop(ctx, true) : null, child: const Text('تأكيد المرتجع')),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          ]),
        ));
      }),
    );
    final a = num.tryParse(amt.text.trim());
    if (ok == true && a != null && mounted) {
      await guarded(context, () async {
        if (widget.viaApproval) {
          final ap = await askApproval(context, widget.repo, widget.tenantId, o['id'] as String, 'refund');
          if (ap == null) throw 'اتلغى المرتجع';
          await widget.repo.refundOrderApproved(o['id'] as String, a, method, reason, restock, ap);
        } else {
          await widget.repo.refundOrder(o['id'] as String, a, method, reason, restock);
        }
      }, () { _reload(); if (mounted) showSuccessCheck(context, label: 'تم المرتجع'); });
    }
  }

  Future<void> _exchange(Rec o) async {
    final lines = await widget.repo.orderLines(o['id'] as String);
    final menu = await widget.repo.menu(widget.tenantId);
    if (!mounted) return;
    final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: context, builder: (_) => ExchangeSheet(repo: widget.repo, tenantId: widget.tenantId, order: o, lines: lines, menu: menu));
    if (ok == true) { _reload(); if (mounted) showSuccessCheck(context, label: 'تم التبديل'); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المرتجعات')),
        body: FutureBuilder<List<Rec>>(
          future: f,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(16), child: Skel(h: 90, r: 20));
            if (s.hasError) return Column(children: [const Empty('تعذر التحميل'), TextButton(onPressed: _reload, child: const Text('حاول تاني'))]);
            final l = s.data!;
            if (l.isEmpty) return const Empty('مفيش طلبات مدفوعة في آخر يومين', icon: Icons.receipt_long_outlined);
            return ListView(padding: const EdgeInsets.all(16), children: [
              const Notice('المرتجع بيسجّل فلوس رجعت للعميل برّه التطبيق. مرتجع المخزون اختياري.'),
              for (final o in l)
                Container(
                  margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('طلب رقم ${o['number']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${money(o['due'] as num)} ج${((o['refunded_total'] as num?) ?? 0) > 0 ? ' • اترجّع ${money(o['refunded_total'] as num)} ج' : ''}', style: const TextStyle(color: Ds.muted, fontSize: 12.5)),
                    ])),
                    if (Features.of(context).on('exchanges')) ...[IconButton(tooltip: 'تبديل', onPressed: () => _exchange(o), icon: const Icon(Icons.swap_horiz)), const SizedBox(width: 4)],
                    OutlinedButton(onPressed: ((o['refunded_total'] as num?) ?? 0) >= (o['due'] as num) ? null : () => _refund(o), child: const Text('مرتجع')),
                  ]),
                ),
            ]);
          },
        ),
      );
}
