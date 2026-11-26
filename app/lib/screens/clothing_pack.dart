import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../features.dart';
import '../theme.dart';
import 'common.dart';
import 'perfume_pack.dart';

String _m(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

/// Products grouped by season, with units sold in the last 90 days. A product with no sale for 30 days is marked slow
/// and gets a suggested price (20% off). It only suggests: the price is never changed here.
class SeasonsPage extends StatelessWidget {
  const SeasonsPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المواسم والراكد')),
        body: Load<List<Rec>>(
          future: () => repo.seasonReport(tenantId),
          builder: (c, rows, reload) {
            final groups = <String, List<Rec>>{};
            for (final r in rows) {
              groups.putIfAbsent((r['season'] as String?) ?? 'من غير موسم', () => []).add(r);
            }
            final keys = groups.keys.toList()..sort((a, b) => a == 'من غير موسم' ? 1 : b == 'من غير موسم' ? -1 : a.compareTo(b));
            return ListView(padding: const EdgeInsets.all(12), children: [
              const Notice('آخر 90 يوم. الصنف اللي ما اتباعش من 30 يوم بيظهر راكد مع سعر مقترح بخصم 20%. التخفيض بإيدك من تعديل السعر.'),
              if (rows.isEmpty) const Empty('مفيش أصناف لسه', icon: Icons.checkroom_outlined),
              for (final k in keys) ...[
                Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 6), child: Text(k, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                for (var i = 0; i < groups[k]!.length; i++)
                  Reveal(index: i, child: Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Material(color: Colors.transparent, child: ListTile(
                      title: Text('${groups[k]![i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        'اتباع ${groups[k]![i]['units']} • ${_m(groups[k]![i]['revenue'] as num)} ج${groups[k]![i]['slow'] == true ? '\nراكد • مقترح ${_m(((groups[k]![i]['price'] as num) * .8))} ج' : ''}',
                        style: TextStyle(color: groups[k]![i]['slow'] == true ? Ds.danger : Ds.muted, fontSize: 12.5),
                      ),
                      isThreeLine: groups[k]![i]['slow'] == true,
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () async {
                        await showModalBottomSheet<void>(isScrollControlled: true, context: c, builder: (_) => _ItemSheet(repo: repo, tenantId: tenantId, row: groups[k]![i]));
                        reload();
                      },
                    )),
                  )),
              ],
            ]);
          },
        ),
      );
}

class _ItemSheet extends StatefulWidget {
  const _ItemSheet({required this.repo, required this.tenantId, required this.row});
  final Repo repo;
  final String tenantId;
  final Rec row;
  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late final TextEditingController season = TextEditingController(text: (widget.row['season'] as String?) ?? '');
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final curveOn = Features.of(context).on('size_curve');
    return SafeArea(child: Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${widget.row['name']}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(controller: season, maxLength: 40, decoration: const InputDecoration(labelText: 'الموسم (مثلا صيف 2026)')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: busy ? null : () async {
            setState(() => busy = true);
            await guarded(context, () => widget.repo.setItemSeason(widget.row['menu_item_id'] as String, season.text), () { if (mounted) Navigator.pop(context); });
            if (mounted) setState(() => busy = false);
          },
          child: const Text('احفظ الموسم'),
        ),
        if (Features.of(context).on('attributes')) ...[
          const SizedBox(height: 14),
          AttributesEditor(repo: widget.repo, tenantId: widget.tenantId, itemId: widget.row['menu_item_id'] as String),
        ],
        if (curveOn) ...[
          const SizedBox(height: 14),
          const Text('منحنى المقاسات', style: TextStyle(fontWeight: FontWeight.w700)),
          Load<List<Rec>>(
            future: () => widget.repo.sizeCurve(widget.tenantId, widget.row['menu_item_id'] as String),
            builder: (c, curve, _) {
              final total = curve.fold<num>(0, (a, r) => a + (r['units'] as num));
              if (curve.isEmpty) return const Padding(padding: EdgeInsets.all(8), child: Text('مفيش مبيعات لسه', style: TextStyle(color: Ds.muted)));
              return Column(children: [
                for (final r in curve) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
                  SizedBox(width: 56, child: Text('${r['size']}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                  Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(minHeight: 10, value: total == 0 ? 0 : (r['units'] as num) / total, backgroundColor: Ds.alt, color: Ds.primary))),
                  SizedBox(width: 64, child: Text('${r['units']} (${total == 0 ? 0 : ((r['units'] as num) * 100 / total).round()}%)', textAlign: TextAlign.end, style: const TextStyle(fontSize: 12))),
                ])),
              ]);
            },
          ),
        ],
      ])),
    ));
  }
}
