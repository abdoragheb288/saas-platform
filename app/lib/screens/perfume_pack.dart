import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../theme.dart';
import 'common.dart';

String _id() {
  final r = DateTime.now().microsecondsSinceEpoch.toRadixString(16).padLeft(12, '0');
  final x = (DateTime.now().millisecondsSinceEpoch * 7919).toRadixString(16).padLeft(20, '0').substring(0, 20);
  return '${r.substring(r.length - 8)}-${x.substring(0, 4)}-4${x.substring(4, 7)}-8${x.substring(7, 10)}-${(r + x).substring(0, 12)}';
}

/// Turns bottles into ml of a second material. Stock and cost per ml follow. Testers and samples go through the wastage page.
class DecantPage extends StatefulWidget {
  const DecantPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  State<DecantPage> createState() => _DecantPageState();
}

class _DecantPageState extends State<DecantPage> {
  String? bottle, ml;
  final bottles = TextEditingController(text: '1'), per = TextEditingController();
  bool busy = false;
  String? result;
  late final String key = _id();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('تفريغ الزجاجات')),
        body: Load<List<Rec>>(
          future: () => widget.repo.materials(widget.tenantId),
          builder: (c, mats, reload) {
            final bs = mats.where((m) => m['unit'] == 'piece').toList(), ms = mats.where((m) => m['unit'] == 'ml').toList();
            final n = num.tryParse(bottles.text.trim()), p = num.tryParse(per.text.trim());
            final ok = bottle != null && ml != null && n != null && n > 0 && p != null && p > 0;
            Widget pick(String label, List<Rec> list, String? v, void Function(String?) set) => DropdownButtonFormField<String>(
                  isExpanded: true, initialValue: v, decoration: InputDecoration(labelText: label),
                  items: [for (final m in list) DropdownMenuItem(value: m['id'] as String, child: Text('${m['name']}  (${m['stock']})', overflow: TextOverflow.ellipsis))],
                  onChanged: (x) => setState(() => set(x)),
                );
            return ListView(padding: const EdgeInsets.all(14), children: [
              const Notice('الزجاجة تتحسب بالقطعة والمل في خامة تانية بالمل. التكلفة للمل بتتحسب من تكلفة الزجاجة. التستر والعينات من صفحة الهالك.'),
              if (bs.isEmpty || ms.isEmpty) const Empty('محتاج خامة بالقطعة (الزجاجة) وخامة بالمل', icon: Icons.science_outlined),
              if (bs.isNotEmpty && ms.isNotEmpty) ...[
                pick('الزجاجة', bs, bottle, (x) => bottle = x),
                const SizedBox(height: 8),
                pick('خامة المل', ms, ml, (x) => ml = x),
                Row(children: [
                  Expanded(child: TextField(controller: bottles, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'عدد الزجاجات'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: per, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'مل في الزجاجة'))),
                ]),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: !ok || busy ? null : () async {
                    setState(() { busy = true; result = null; });
                    await guarded(context, () async {
                      final r = await widget.repo.decantBottles(bottle!, ml!, n, p, key);
                      result = 'اتضاف ${r['ml']} مل${r['cost_per_ml'] == null ? ' (التكلفة مجهولة)' : ' • ${r['cost_per_ml']} ج للمل'}';
                    }, reload);
                    if (mounted) setState(() => busy = false);
                  },
                  child: const Text('فرّغ'),
                ),
                if (result != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(result!, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, color: Ds.success))),
              ],
            ]);
          },
        ),
      );
}

/// Key/value pairs for one product (scent family, notes, concentration). Used from the item sheet.
class AttributesEditor extends StatefulWidget {
  const AttributesEditor({super.key, required this.repo, required this.tenantId, required this.itemId});
  final Repo repo;
  final String tenantId, itemId;
  @override
  State<AttributesEditor> createState() => _AttributesEditorState();
}

class _AttributesEditorState extends State<AttributesEditor> {
  final k = TextEditingController(), v = TextEditingController();
  int tick = 0;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('الخصائص', style: TextStyle(fontWeight: FontWeight.w700)),
        Load<List<Rec>>(
          key: ValueKey(tick),
          future: () => widget.repo.itemAttributes(widget.tenantId, widget.itemId),
          builder: (c, list, _) => Wrap(spacing: 6, runSpacing: 6, children: [
            for (final a in list)
              InputChip(
                label: Text('${a['key']}: ${a['value']}', overflow: TextOverflow.ellipsis),
                onDeleted: () => guarded(context, () => widget.repo.setItemAttribute(widget.itemId, '${a['key']}', ''), () => setState(() => tick++)),
              ),
          ]),
        ),
        Row(children: [
          Expanded(child: TextField(controller: k, maxLength: 30, decoration: const InputDecoration(labelText: 'الاسم (مثلا عائلة)'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: v, maxLength: 100, decoration: const InputDecoration(labelText: 'القيمة'))),
        ]),
        OutlinedButton(
          onPressed: () => guarded(context, () => widget.repo.setItemAttribute(widget.itemId, k.text, v.text), () { k.clear(); v.clear(); setState(() => tick++); }),
          child: const Text('أضف خاصية'),
        ),
      ]);
}
