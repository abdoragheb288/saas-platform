import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../theme.dart';
import 'common.dart';

/// Promotions (ready-made discounts) and price lists. Everyone can see them; owner or manager edits.
class OffersPage extends StatefulWidget {
  const OffersPage({super.key, required this.repo, required this.tenantId, required this.canEdit});
  final Repo repo;
  final String tenantId;
  final bool canEdit;
  @override
  State<OffersPage> createState() => _OffersPageState();
}

class _OffersPageState extends State<OffersPage> {
  int seg = 0;
  late Future<(List<Rec>, List<Rec>)> f = _load();

  Future<(List<Rec>, List<Rec>)> _load() async => (await widget.repo.promotions(widget.tenantId), await widget.repo.priceLists(widget.tenantId));
  void _reload() => setState(() => f = _load());

  String _promoText(Rec p) {
    final v = p['value'] as num;
    final mn = p['min_total'] as num;
    return '${p['kind'] == 'percent' ? '${money(v)}%' : '${money(v)} ج'}${mn > 0 ? '  •  من ${money(mn)} ج' : ''}${p['active'] == true ? '' : '  •  موقوف'}';
  }

  Future<void> _editPromo(Rec? p) async {
    final name = TextEditingController(text: p == null ? '' : '${p['name']}');
    final value = TextEditingController(text: p == null ? '' : money(p['value'] as num));
    final min = TextEditingController(text: p == null || (p['min_total'] as num) == 0 ? '' : money(p['min_total'] as num));
    var kind = p == null ? 'percent' : p['kind'] as String;
    var active = p?['active'] != false;
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
        title: Text(p == null ? 'عرض جديد' : 'تعديل العرض'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: name, maxLength: 60, decoration: const InputDecoration(labelText: 'اسم العرض', counterText: '', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: 'percent', label: Text('نسبة %')), ButtonSegment(value: 'amount', label: Text('مبلغ ج'))],
              selected: {kind},
              onSelectionChanged: (v) => set(() => kind = v.first),
            ),
            const SizedBox(height: 10),
            TextField(controller: value, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: kind == 'percent' ? 'نسبة الخصم' : 'مبلغ الخصم', border: const OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: min, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'أقل قيمة للطلب (اختياري)', border: OutlineInputBorder())),
            if (p != null) SwitchListTile(contentPadding: EdgeInsets.zero, value: active, title: const Text('شغّال'), onChanged: (v) => set(() => active = v)),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: Ds.danger))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            final v = num.tryParse(value.text.trim().replaceAll(',', '.'));
            final m = min.text.trim().isEmpty ? 0 : num.tryParse(min.text.trim().replaceAll(',', '.'));
            if (name.text.trim().isEmpty) { set(() => err = 'اكتب اسم العرض'); return; }
            if (v == null || v <= 0 || (kind == 'percent' && v > 100) || v > 100000) { set(() => err = kind == 'percent' ? 'النسبة من 1 لـ 100' : 'اكتب مبلغ صحيح'); return; }
            if (m == null || m < 0) { set(() => err = 'أقل قيمة للطلب غير صحيحة'); return; }
            Navigator.pop(ctx, true);
          }, child: const Text('حفظ')),
        ],
      )),
    );
    if (ok == true && mounted) {
      await guarded(context, () async {
        await widget.repo.savePromotion(widget.tenantId, p?['id'] as String?, name.text.trim(), kind, num.parse(value.text.trim().replaceAll(',', '.')), min.text.trim().isEmpty ? 0 : num.parse(min.text.trim().replaceAll(',', '.')), active);
      }, _reload);
    }
  }

  Future<void> _editList(Rec? l) async {
    final name = TextEditingController(text: l == null ? '' : '${l['name']}');
    var active = l?['active'] != false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
        title: Text(l == null ? 'قائمة أسعار جديدة' : 'تعديل القائمة'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: name, maxLength: 60, decoration: const InputDecoration(labelText: 'اسم القائمة (مثلاً جملة أو توصيل)', counterText: '', border: OutlineInputBorder())),
          if (l != null) SwitchListTile(contentPadding: EdgeInsets.zero, value: active, title: const Text('شغّالة'), onChanged: (v) => set(() => active = v)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () { if (name.text.trim().isNotEmpty) Navigator.pop(ctx, true); }, child: const Text('حفظ')),
        ],
      )),
    );
    if (ok == true && mounted) {
      await guarded(context, () async {
        final id = await widget.repo.savePriceList(widget.tenantId, l?['id'] as String?, name.text.trim(), active);
        if (l == null && mounted) { _reload(); await _prices(id, name.text.trim()); }
      }, _reload);
    }
  }

  Future<void> _prices(String listId, String listName) async {
    final menu = (await widget.repo.menu(widget.tenantId)).where((m) => m['active'] == true).toList();
    final cur = {for (final r in await widget.repo.priceListItems(listId)) if (r['variant_id'] == null) r['menu_item_id'] as String: r['price'] as num};
    final keep = [for (final r in await widget.repo.priceListItems(listId)) if (r['variant_id'] != null) r];
    final ctl = {for (final m in menu) m['id'] as String: TextEditingController(text: cur[m['id']] == null ? '' : money(cur[m['id']]!))};
    if (!mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, 14 + MediaQuery.of(ctx).viewInsets.bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .85),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('أسعار «$listName»', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19)),
              const Padding(padding: EdgeInsets.only(top: 4, bottom: 10), child: Text('اكتب سعر القائمة للمنتج. اللي تسيبه فاضي بيفضل بسعر المنيو.', style: TextStyle(color: Ds.muted, fontSize: 12))),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final m in menu)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(children: [
                        Expanded(child: Text('${m['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                        const SizedBox(width: 8),
                        SizedBox(width: 120, child: TextField(controller: ctl[m['id']], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(isDense: true, hintText: money(m['price'] as num), suffixText: 'ج', border: const OutlineInputBorder()))),
                      ]),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), child: const Text('حفظ الأسعار')),
            ]),
          ),
        ),
      ),
    );
    if (ok == true && mounted) {
      final rows = <Map<String, dynamic>>[...keep.map((r) => {'menu_item_id': r['menu_item_id'], 'variant_id': r['variant_id'], 'price': r['price']})];
      for (final e in ctl.entries) {
        final v = num.tryParse(e.value.text.trim().replaceAll(',', '.'));
        if (v != null && v >= 0 && v <= 100000) rows.add({'menu_item_id': e.key, 'variant_id': null, 'price': v});
      }
      await guarded(context, () => widget.repo.setPriceListItems(widget.tenantId, listId, rows), () { if (mounted) toast(context, 'اتحفظت أسعار القائمة'); });
    }
  }

  Future<void> _delete(String what, Future<void> Function() f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حذف $what؟'),
        content: const Text('الطلبات اللي اتسجلت قبل كده مش هتتغير.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(style: FilledButton.styleFrom(backgroundColor: Ds.danger), onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف'))],
      ),
    );
    if (ok == true && mounted) await guarded(context, f, _reload);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('العروض وقوائم الأسعار')),
        floatingActionButton: !widget.canEdit ? null : FloatingActionButton.extended(
          onPressed: () => seg == 0 ? _editPromo(null) : _editList(null),
          icon: const Icon(Icons.add),
          label: Text(seg == 0 ? 'عرض' : 'قائمة'),
        ),
        body: FutureBuilder<(List<Rec>, List<Rec>)>(
          future: f,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            if (s.hasError) return Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Empty('تعذر التحميل'), TextButton(onPressed: _reload, child: const Text('حاول تاني'))]);
            final (promos, lists) = s.data!;
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [ButtonSegment(value: 0, label: Text('العروض')), ButtonSegment(value: 1, label: Text('قوائم الأسعار'))],
                    selected: {seg},
                    onSelectionChanged: (v) => setState(() => seg = v.first),
                  ),
                ),
              ),
              Expanded(
                child: seg == 0
                    ? (promos.isEmpty
                        ? const Empty('مفيش عروض لسه. ضيف عرض زي «خصم 10%» والكاشير يطبّقه بضغطة.', icon: Icons.local_offer_outlined)
                        : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 90), children: [
                            for (final p in promos)
                              Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: ListTile(
                                  title: Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  subtitle: Text(_promoText(p)),
                                  onTap: widget.canEdit ? () => _editPromo(p) : null,
                                  trailing: !widget.canEdit ? null : IconButton(tooltip: 'حذف العرض', icon: const Icon(Icons.delete_outline), onPressed: () => _delete('العرض', () => widget.repo.deletePromotion(p['id'] as String))),
                                ),
                              ),
                          ]))
                    : (lists.isEmpty
                        ? const Empty('مفيش قوائم أسعار. اعمل قائمة زي «جملة» أو «توصيل» بأسعار مختلفة.', icon: Icons.price_change_outlined)
                        : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 90), children: [
                            for (final l in lists)
                              Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: ListTile(
                                  title: Text('${l['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  subtitle: Text(l['active'] == true ? 'اضغط لتعديل الأسعار' : 'موقوفة'),
                                  onTap: widget.canEdit ? () => _prices(l['id'] as String, '${l['name']}') : null,
                                  trailing: !widget.canEdit ? null : Row(mainAxisSize: MainAxisSize.min, children: [
                                    IconButton(tooltip: 'تعديل الاسم', icon: const Icon(Icons.edit_outlined), onPressed: () => _editList(l)),
                                    IconButton(tooltip: 'حذف القائمة', icon: const Icon(Icons.delete_outline), onPressed: () => _delete('القائمة', () => widget.repo.deletePriceList(l['id'] as String))),
                                  ]),
                                ),
                              ),
                          ])),
              ),
            ]);
          },
        ),
      );
}

/// Cashier: pick a promotion for one unpaid order. Returns true when something was applied.
Future<bool> pickPromotion(BuildContext c, Repo repo, String tenantId, Rec order) async {
  final list = (await repo.promotions(tenantId)).where((p) => p['active'] == true).toList();
  if (!c.mounted) return false;
  final picked = await _pickSheet(c, 'اختار عرض', 'مفيش عروض شغّالة. المدير يقدر يضيف من «العروض».', [for (final p in list) (p['id'] as String, '${p['name']}', p['kind'] == 'percent' ? '${money(p['value'] as num)}%' : '${money(p['value'] as num)} ج')], clearLabel: ((order['discount_amount'] as num?) ?? 0) > 0 ? 'شيل الخصم' : null);
  if (picked == null || !c.mounted) return false;
  var done = false;
  await guarded(c, () async { await repo.applyPromotion(order['id'] as String, picked.isEmpty ? null : picked); done = true; });
  return done;
}

Future<bool> pickPriceList(BuildContext c, Repo repo, String tenantId, Rec order) async {
  final list = (await repo.priceLists(tenantId)).where((p) => p['active'] == true).toList();
  if (!c.mounted) return false;
  final picked = await _pickSheet(c, 'اختار قائمة أسعار', 'مفيش قوائم أسعار. المدير يقدر يضيف من «العروض».', [for (final p in list) (p['id'] as String, '${p['name']}', '')], clearLabel: 'سعر المنيو العادي');
  if (picked == null || !c.mounted) return false;
  var done = false;
  await guarded(c, () async { await repo.applyPriceList(order['id'] as String, picked.isEmpty ? null : picked); done = true; });
  return done;
}

/// Returns the chosen id, '' for the clear option, null when dismissed.
Future<String?> _pickSheet(BuildContext c, String title, String emptyText, List<(String, String, String)> rows, {String? clearLabel}) =>
    showModalBottomSheet<String>(
      context: c,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19)),
            const SizedBox(height: 10),
            if (rows.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text(emptyText, style: const TextStyle(color: Ds.muted))),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final r in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Pressable(
                      onTap: () => Navigator.pop(ctx, r.$1),
                      scale: .98,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(color: Ds.bg, borderRadius: BorderRadius.circular(16)),
                        child: Row(children: [
                          Expanded(child: Text(r.$2, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
                          if (r.$3.isNotEmpty) Text(r.$3, style: const TextStyle(fontWeight: FontWeight.w700, color: Ds.primaryDark)),
                        ]),
                      ),
                    ),
                  ),
                if (clearLabel != null) TextButton(onPressed: () => Navigator.pop(ctx, ''), child: Text(clearLabel)),
              ]),
            ),
          ]),
        ),
      ),
    );
