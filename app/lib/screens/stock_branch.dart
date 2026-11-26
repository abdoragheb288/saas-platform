import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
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

num? _n(String s) => num.tryParse(s.trim().replaceAll(',', '.'));
String _q(num q) => q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
const _units = {'g': 'جم', 'ml': 'مل', 'piece': 'قطعة'};
String _d(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Owner / manager: second branch and stock moves between branches. Each branch keeps its own copy of a material.
class TransfersPage extends StatelessWidget {
  const TransfersPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  Future<void> _newBranch(BuildContext c, VoidCallback reload) async {
    final ctl = TextEditingController();
    final name = await showDialog<String>(
      context: c,
      builder: (_) => AlertDialog(
        title: const Text('فرع جديد'),
        content: TextField(controller: ctl, autofocus: true, maxLength: 60, decoration: const InputDecoration(labelText: 'اسم الفرع')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('إضافة')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !c.mounted) return;
    await guarded(c, () async { await repo.createBranch(tenantId, name.trim()); }, reload);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('تحويل بين الفروع')),
        body: Load<(List<Rec>, List<Rec>)>(
          future: () async => (await repo.materials(tenantId), await repo.branches(tenantId)),
          live: () => repo.changes(['raw_materials', 'branches']),
          builder: (c, data, reload) {
            final mats = data.$1.where((m) => m['active'] != false).toList(), branches = data.$2;
            String branchName(Object? id) => '${branches.where((b) => b['id'] == id).map((b) => b['name']).firstOrNull ?? branches.where((b) => b['is_default'] == true).map((b) => b['name']).firstOrNull ?? ''}';
            return ListView(padding: const EdgeInsets.all(12), children: [
              const Notice('كل فرع له رصيده الخاص من الخامة. التحويل بينقص من هنا ويزيد في الفرع التاني، ومتسجل في حركة المخزون.'),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Align(alignment: AlignmentDirectional.centerStart, child: OutlinedButton.icon(onPressed: () => _newBranch(c, reload), icon: const Icon(Icons.add_business_outlined), label: Text(branches.length < 2 ? 'ضيف فرع تاني' : 'فرع جديد'))),
              ),
              if (branches.length < 2) const Empty('ضيف فرع تاني الأول وبعدين حوّل له مخزون', icon: Icons.store_outlined),
              if (branches.length >= 2)
                for (var i = 0; i < mats.length; i++)
                  Reveal(index: i, child: Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: Colors.transparent,
                      child: ListTile(
                        title: Text('${mats[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${branchName(mats[i]['branch_id'])} • ${_q(mats[i]['stock'] as num)} ${_units[mats[i]['unit']] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: const Icon(Icons.swap_horiz),
                        onTap: () async {
                          final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: c, builder: (_) => _TransferSheet(repo: repo, mat: mats[i], branches: branches.where((b) => b['id'] != mats[i]['branch_id'] && !(mats[i]['branch_id'] == null && b['is_default'] == true)).toList()));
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

class _TransferSheet extends StatefulWidget {
  const _TransferSheet({required this.repo, required this.mat, required this.branches});
  final Repo repo;
  final Rec mat;
  final List<Rec> branches;
  @override
  State<_TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<_TransferSheet> {
  String? to;
  final qty = TextEditingController(), note = TextEditingController();
  final key = _uuid();
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final n = _n(qty.text);
    final ok = to != null && n != null && n > 0 && n <= (widget.mat['stock'] as num);
    return SafeArea(child: Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('تحويل «${widget.mat['name']}»', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('المتاح ${_q(widget.mat['stock'] as num)} ${_units[widget.mat['unit']] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: Ds.muted, fontSize: 12.5)),
        const SizedBox(height: 12),
        const Text('إلى فرع', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final b in widget.branches)
            ChoiceChip(label: Text('${b['name']}'), selected: to == b['id'], labelStyle: TextStyle(fontWeight: FontWeight.w600, color: to == b['id'] ? Colors.white : Ds.ink), onSelected: (_) => setState(() => to = b['id'] as String)),
        ]),
        const SizedBox(height: 12),
        TextField(controller: qty, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'الكمية')),
        const SizedBox(height: 8),
        TextField(controller: note, maxLength: 150, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: !ok || busy ? null : () async {
            setState(() => busy = true);
            await guarded(context, () async { await widget.repo.transferStock(widget.mat['id'] as String, to!, n, note.text.trim().isEmpty ? null : note.text.trim(), key); }, () { if (mounted) Navigator.pop(context, true); });
            if (mounted) setState(() => busy = false);
          },
          child: const Text('حوّل'),
        ),
      ]),
    ));
  }
}

/// Owner / manager: stock that came in with an expiry date. The earliest expiry is used first; expired stock is written off.
class BatchesPage extends StatelessWidget {
  const BatchesPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الدفعات والصلاحية')),
        body: Load<(List<Rec>, List<Rec>)>(
          future: () async => (await repo.expiringBatches(tenantId, 14), await repo.materials(tenantId)),
          live: () => repo.changes(['stock_batches', 'raw_materials']),
          builder: (c, data, reload) {
            final list = data.$1, mats = data.$2.where((m) => m['active'] != false).toList();
            return ListView(padding: const EdgeInsets.all(12), children: [
              const Notice('سجّل كل وارد بتاريخ انتهائه. البيع بياخد من الدفعة الأقرب انتهاءً الأول، والمنتهي بتشيله من المخزون من هنا ويظهر في الهالك.'),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Align(alignment: AlignmentDirectional.centerStart, child: FilledButton.icon(
                  onPressed: mats.isEmpty ? null : () async {
                    final ok = await showModalBottomSheet<bool>(isScrollControlled: true, context: c, builder: (_) => _AddBatch(repo: repo, mats: mats));
                    if (ok == true) reload();
                  },
                  icon: const Icon(Icons.add), label: const Text('وارد جديد'),
                )),
              ),
              if (list.isEmpty) const Empty('مفيش دفعات منتهية أو قربت تنتهي خلال أسبوعين', icon: Icons.event_available_outlined),
              for (var i = 0; i < list.length; i++)
                Reveal(index: i, child: Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: Colors.transparent,
                    child: ListTile(
                      title: Text('${list[i]['material']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${list[i]['expired'] == true ? 'منتهي' : 'ينتهي'} ${list[i]['expires_on']} • ${_q(list[i]['qty_remaining'] as num)} ${_units[list[i]['unit']] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: list[i]['expired'] == true ? Ds.danger : Ds.muted)),
                      trailing: list[i]['expired'] == true
                          ? TextButton(onPressed: () => guarded(c, () async { await repo.writeOffBatch(list[i]['id'] as String); }, reload), child: const Text('شيله من المخزون'))
                          : null,
                    ),
                  ),
                )),
            ]);
          },
        ),
      );
}

class _AddBatch extends StatefulWidget {
  const _AddBatch({required this.repo, required this.mats});
  final Repo repo;
  final List<Rec> mats;
  @override
  State<_AddBatch> createState() => _AddBatchState();
}

class _AddBatchState extends State<_AddBatch> {
  String? mat;
  DateTime? exp;
  final qty = TextEditingController(), note = TextEditingController();
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final n = _n(qty.text);
    final ok = mat != null && n != null && n > 0;
    return SafeArea(child: Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('وارد جديد', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          isExpanded: true, decoration: const InputDecoration(labelText: 'الخامة'), initialValue: mat,
          items: [for (final m in widget.mats) DropdownMenuItem(value: m['id'] as String, child: Text('${m['name']}', overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => mat = v),
        ),
        const SizedBox(height: 8),
        TextField(controller: qty, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'الكمية')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () async {
            final now = DateTime.now();
            final d = await showDatePicker(context: context, initialDate: exp ?? now.add(const Duration(days: 30)), firstDate: now.subtract(const Duration(days: 30)), lastDate: now.add(const Duration(days: 3000)));
            if (d != null) setState(() => exp = d);
          },
          icon: const Icon(Icons.event_outlined),
          label: Text(exp == null ? 'تاريخ الانتهاء (اختياري)' : _d(exp!)),
        ),
        const SizedBox(height: 8),
        TextField(controller: note, maxLength: 150, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: !ok || busy ? null : () async {
            setState(() => busy = true);
            await guarded(context, () async { await widget.repo.addBatch(mat!, n, exp, note.text.trim().isEmpty ? null : note.text.trim()); }, () { if (mounted) Navigator.pop(context, true); });
            if (mounted) setState(() => busy = false);
          },
          child: const Text('سجّل'),
        ),
      ]),
    ));
  }
}
