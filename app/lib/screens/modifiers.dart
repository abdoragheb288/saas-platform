import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../theme.dart';
import 'common.dart';

/// Owner / manager: add-ons that can be ticked on a product when taking an order.
class ModifiersPage extends StatelessWidget {
  const ModifiersPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الإضافات')),
        body: Load<List<Rec>>(
          future: () => repo.modifiers(tenantId),
          live: () => repo.changes(['modifiers']),
          builder: (c, rows, reload) => ListView(padding: const EdgeInsets.all(12), children: [
            FilledButton.icon(
              onPressed: () async {
                final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: c, builder: (_) => _EditModifier(repo: repo, tenantId: tenantId));
                if (ok == true) reload();
              },
              icon: const Icon(Icons.add),
              label: const Text('إضافة جديدة'),
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty) const Empty('لسه مفيش إضافات. ضيف مثلًا «لبن لوز» أو «جبنة زيادة»', icon: Icons.add_circle_outline),
            for (var i = 0; i < rows.length; i++)
              Reveal(index: i, child: Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: Colors.transparent,
                  child: ListTile(
                    title: Text('${rows[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(rows[i]['active'] == true ? '+${money(rows[i]['price'] as num)} ج' : 'موقوفة'),
                    onTap: () async {
                      final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: c, builder: (_) => _EditModifier(repo: repo, tenantId: tenantId, row: rows[i]));
                      if (ok == true) reload();
                    },
                    trailing: Switch(
                      value: rows[i]['active'] == true,
                      onChanged: (v) => guarded(c, () => repo.saveModifier(tenantId, rows[i]['id'] as String, rows[i]['name'] as String, rows[i]['price'] as num, v), reload),
                    ),
                  ),
                ),
              )),
          ]),
        ),
      );
}

class _EditModifier extends StatefulWidget {
  const _EditModifier({required this.repo, required this.tenantId, this.row});
  final Repo repo;
  final String tenantId;
  final Rec? row;
  @override
  State<_EditModifier> createState() => _EditModifierState();
}

class _EditModifierState extends State<_EditModifier> {
  late final name = TextEditingController(text: widget.row?['name'] as String? ?? '');
  late final price = TextEditingController(text: widget.row == null ? '' : money(widget.row!['price'] as num));
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final n = name.text.trim();
    final p = price.text.trim().isEmpty ? 0 : num.tryParse(price.text.trim().replaceAll(',', '.'));
    if (n.isEmpty || n.length > 40) { toast(context, 'اكتب اسم الإضافة'); return; }
    if (p == null || p < 0) { toast(context, 'السعر لازم يكون رقم صحيح'); return; }
    setState(() => busy = true);
    await guarded(context, () async {
      await widget.repo.saveModifier(widget.tenantId, widget.row?['id'] as String?, n, p, widget.row?['active'] != false);
      if (mounted) Navigator.pop(context, true);
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.row == null ? 'إضافة جديدة' : 'تعديل الإضافة', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          TextField(controller: name, maxLength: 40, decoration: const InputDecoration(labelText: 'الاسم')),
          TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'السعر الزيادة (ج)', hintText: '0')),
          const SizedBox(height: 12),
          FilledButton(onPressed: busy ? null : _save, child: const Text('حفظ')),
          if (widget.row != null)
            TextButton(
              onPressed: busy ? null : () async {
                final nav = Navigator.of(context);
                await guarded(context, () async {
                  await widget.repo.deleteModifier(widget.row!['id'] as String);
                  nav.pop(true);
                });
              },
              child: const Text('حذف'),
            ),
        ])),
      );
}
