import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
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

const expenseCategories = ['إيجار', 'مرتبات', 'كهرباء ومياه', 'صيانة', 'مواصلات', 'تسويق', 'أخرى'];

class _XData {
  const _XData(this.rows, this.report);
  final List<Rec> rows;
  final Rec report;
}

/// Owner / manager: money paid out of the business, with a total per category.
class ExpensesPage extends StatelessWidget {
  const ExpensesPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المصروفات')),
        body: Load<_XData>(
          future: () async => _XData(await repo.expenses(tenantId), await repo.expenseReport(tenantId)),
          live: () => repo.changes(['expenses']),
          builder: (c, d, reload) {
            final cats = (d.report['by_category'] as List?) ?? const [];
            return ListView(padding: const EdgeInsets.all(12), children: [
              FilledButton.icon(
                onPressed: () async {
                  final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: c, builder: (_) => _NewExpense(repo: repo, tenantId: tenantId));
                  if (ok == true) reload();
                },
                icon: const Icon(Icons.add),
                label: const Text('تسجيل مصروف'),
              ),
              const SizedBox(height: 12),
              Card(child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Expanded(child: Text('إجمالي المصروفات', style: TextStyle(color: Ds.muted))),
                    Text('${money(d.report['total'] as num)} ج', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  ]),
                  for (final k in cats) Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [Expanded(child: Text('${k['category']}')), Text('${money(k['total'] as num)} ج')]),
                  ),
                ]),
              )),
              const SizedBox(height: 8),
              if (d.rows.isEmpty) const Empty('لسه مفيش مصروفات مسجلة', icon: Icons.receipt_long_outlined),
              for (var i = 0; i < d.rows.length; i++)
                Reveal(index: i, child: Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text('${d.rows[i]['category']}', style: TextStyle(decoration: d.rows[i]['voided_at'] != null ? TextDecoration.lineThrough : null)),
                    subtitle: Text('${d.rows[i]['spent_on']}${(d.rows[i]['note'] ?? '') == '' ? '' : ' · ${d.rows[i]['note']}'}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('${money(d.rows[i]['amount'] as num)} ج', style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (d.rows[i]['voided_at'] == null)
                        IconButton(
                          tooltip: 'إلغاء المصروف',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => guarded(c, () => repo.voidExpense(d.rows[i]['id'] as String), reload),
                        ),
                    ]),
                  ),
                )),
            ]);
          },
        ),
      );
}

class _NewExpense extends StatefulWidget {
  const _NewExpense({required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  State<_NewExpense> createState() => _NewExpenseState();
}

class _NewExpenseState extends State<_NewExpense> {
  String cat = expenseCategories.first;
  final amount = TextEditingController(), note = TextEditingController();
  String? attempt;
  bool busy = false;

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final a = num.tryParse(amount.text.trim().replaceAll(',', '.'));
    if (a == null || a <= 0) { toast(context, 'اكتب مبلغ أكبر من صفر'); return; }
    setState(() => busy = true);
    await guarded(context, () async {
      await widget.repo.recordExpense(widget.tenantId, a, cat, note.text.trim().isEmpty ? null : note.text.trim(), attempt ??= _key());
      if (mounted) Navigator.pop(context, true);
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('تسجيل مصروف', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in expenseCategories) ChoiceChip(label: Text(k), selected: cat == k, onSelected: (_) => setState(() => cat = k)),
          ]),
          const SizedBox(height: 10),
          TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'المبلغ (ج)')),
          const SizedBox(height: 8),
          TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: busy ? null : _save, child: const Text('حفظ'))),
        ])),
      );
}
