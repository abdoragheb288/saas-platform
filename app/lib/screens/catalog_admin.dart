import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../logic/catalog.dart';
import 'common.dart';
import '../theme.dart';

/// Owner / manager screen: products grouped by category, categories, raw materials and stock.
/// Raw materials and recipes need the inventory module; without it only products and categories show.
class CatalogAdmin extends StatefulWidget {
  const CatalogAdmin({super.key, required this.repo, required this.tenantId, required this.hasInventory, this.hasRecipes = false});
  final Repo repo;
  final String tenantId;
  final bool hasInventory;
  final bool hasRecipes;
  @override
  State<CatalogAdmin> createState() => _CatalogAdminState();
}

class _Data {
  const _Data(this.menu, this.cats, this.mats, this.recipes);
  final List<Rec> menu, cats, mats, recipes;
}

class _CatalogAdminState extends State<CatalogAdmin> {
  int seg = 0; // 0 products, 1 categories, 2 materials

  Future<_Data> _fetch() async {
    final r = widget.repo, t = widget.tenantId;
    final menu = await r.menu(t);
    final cats = await r.categories(t);
    final mats = widget.hasInventory ? await r.materials(t) : <Rec>[];
    final recipes = widget.hasRecipes ? await r.recipes(t) : <Rec>[];
    return _Data(menu, cats, mats, recipes);
  }

  @override
  Widget build(BuildContext context) => Load<_Data>(
        future: _fetch,
        live: () => widget.repo.changes(['raw_materials']),
        builder: (c, d, reload) {
          final low = d.mats.where(isLow).length;
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(value: 0, label: _SegLabel('المنتجات')),
                    const ButtonSegment(value: 1, label: _SegLabel('التصنيفات')),
                    if (widget.hasInventory) ButtonSegment(value: 2, label: _SegLabel(low > 0 ? 'المواد الخام ($low)' : 'المواد الخام')),
                  ],
                  selected: {seg},
                  onSelectionChanged: (v) => setState(() => seg = v.first),
                ),
              ),
            ),
            Expanded(
              child: switch (seg) {
                1 => _CategoriesView(repo: widget.repo, tenantId: widget.tenantId, data: d, reload: reload),
                2 => _MaterialsView(repo: widget.repo, tenantId: widget.tenantId, data: d, reload: reload),
                _ => _ProductsView(repo: widget.repo, tenantId: widget.tenantId, data: d, hasRecipes: widget.hasRecipes, reload: reload),
              },
            ),
          ]);
        },
      );
}

// ------------------------------------------------------------------ products

class _ProductsView extends StatefulWidget {
  const _ProductsView({required this.repo, required this.tenantId, required this.data, required this.hasRecipes, required this.reload});
  final Repo repo;
  final String tenantId;
  final _Data data;
  final bool hasRecipes;
  final VoidCallback reload;
  @override
  State<_ProductsView> createState() => _ProductsViewState();
}

class _ProductsViewState extends State<_ProductsView> {
  String query = '';

  Future<void> _edit(Rec? m) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _ProductEditor(repo: widget.repo, tenantId: widget.tenantId, data: widget.data, hasRecipes: widget.hasRecipes, hasInventory: widget.hasRecipes, item: m),
    ));
    if (saved == true) widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final matsById = {for (final m in d.mats) m['id'] as String: m};
    final sections = buildSections(d.menu, d.cats, query: query);
    return ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [
        Expanded(child: TextField(
          onChanged: (v) => setState(() => query = v),
          decoration: InputDecoration(hintText: 'ابحث في المنتجات', prefixIcon: const Icon(Icons.search), isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(24))),
        )),
        const SizedBox(width: 8),
        FilledButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: const Text('منتج')),
      ]),
      const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('تغيير السعر مبيأثرش على الطلبات القديمة. المنتج المتوقف بيختفي من شاشة الطلب.', style: TextStyle(color: Ds.muted, fontSize: 12))),
      if (d.menu.isEmpty) const Empty('لسه مفيش منتجات. ابدأ بإضافة تصنيفات من تبويب «التصنيفات» ثم أضف المنتجات.'),
      for (final sec in sections) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 4),
          child: Row(children: [
            Text(sec.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(width: 8),
            Text('${sec.items.length}', style: const TextStyle(color: Ds.muted, fontSize: 12)),
            const SizedBox(width: 10),
            const Expanded(child: Divider()),
          ]),
        ),
        for (final m in sec.items)
          Reveal(child: Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Mono('${m['name']}'),
              title: Text('${m['name']}', style: TextStyle(fontWeight: FontWeight.w600, color: m['active'] == true ? null : Ds.muted)),
              subtitle: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${money(m['price'] as num)} ج'),
                if (widget.hasRecipes) ..._recipeInfo(m['id'] as String, d.recipes, matsById),
                if (m['active'] != true) const Text('متوقف', style: TextStyle(color: Ds.danger, fontSize: 12)),
              ]),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _edit(m),
            ),
          )),
      ],
      if (d.menu.isNotEmpty && sections.isEmpty) const Empty('مفيش منتجات مطابقة'),
    ]);
  }

  List<Widget> _recipeInfo(String id, List<Rec> recipes, Map<String, Rec> mats) {
    final n = recipes.where((r) => r['menu_item_id'] == id).length;
    if (n == 0) return [const Text('بدون وصفة', style: TextStyle(color: Ds.muted, fontSize: 12))];
    return [
      Text(n == 1 ? 'مكوّن واحد' : n == 2 ? 'مكوّنان' : n <= 10 ? '$n مكوّنات' : '$n مكوّن', style: const TextStyle(color: Ds.muted, fontSize: 12)),
      if (hasShortage(id, recipes, mats)) Text('مخزون ناقص', style: TextStyle(color: Ds.warn, fontSize: 12, fontWeight: FontWeight.w600)),
    ];
  }
}

class _Line {
  _Line(this.materialId, String qty) : qty = TextEditingController(text: qty);
  String? materialId;
  final TextEditingController qty;
}

class _ProductEditor extends StatefulWidget {
  const _ProductEditor({required this.repo, required this.tenantId, required this.data, required this.hasInventory, required this.hasRecipes, this.item});
  final Repo repo;
  final String tenantId;
  final _Data data;
  final bool hasInventory;
  final bool hasRecipes;
  final Rec? item;
  @override
  State<_ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends State<_ProductEditor> {
  late final name = TextEditingController(text: widget.item == null ? '' : '${widget.item!['name']}');
  late final price = TextEditingController(text: widget.item == null ? '' : money(widget.item!['price'] as num));
  late bool active = widget.item?['active'] != false;
  late String? category = () {
    final c = widget.item?['category_id'];
    return widget.data.cats.any((x) => x['id'] == c) ? c as String : null;
  }();
  late final lines = <_Line>[
    if (widget.item != null)
      for (final r in widget.data.recipes.where((r) => r['menu_item_id'] == widget.item!['id'])) _Line(r['raw_material_id'] as String, qtyText(r['qty'] as num)),
  ];
  String? err;
  bool busy = false;

  Rec? _mat(String? id) {
    for (final m in widget.data.mats) { if (m['id'] == id) return m; }
    return null;
  }

  @override
  void dispose() {
    name.dispose();
    price.dispose();
    for (final l in lines) { l.qty.dispose(); }
    super.dispose();
  }

  Future<void> _save() async {
    final p = num.tryParse(price.text.trim().replaceAll(',', '.'));
    if (name.text.trim().isEmpty) { setState(() => err = 'اكتب اسم المنتج'); return; }
    if (p == null || p < 0 || p > 100000) { setState(() => err = 'السعر لازم يكون رقم من 0 لـ 100000'); return; }
    final recipe = <Map<String, dynamic>>[];
    final seen = <String>{};
    if (widget.hasRecipes) {
      for (final l in lines) {
        final q = num.tryParse(l.qty.text.trim().replaceAll(',', '.'));
        if (l.materialId == null) { setState(() => err = 'اختار المادة الخام لكل مكوّن أو احذف الصف الفاضي'); return; }
        if (q == null || q <= 0 || q > 1000000) { setState(() => err = 'كمية كل مكوّن لازم تكون رقم أكبر من صفر'); return; }
        if (!seen.add(l.materialId!)) { setState(() => err = 'مادة خام مكررة في الوصفة'); return; }
        recipe.add({'raw_material_id': l.materialId, 'qty': q});
      }
    }
    setState(() { busy = true; err = null; });
    String? id = widget.item?['id'] as String?;
    try {
      id = await widget.repo.saveMenuItem(widget.tenantId, id, name.text.trim(), p, active, categoryId: category);
    } catch (e) {
      if (mounted) setState(() { busy = false; err = e is String ? e : 'تعذر حفظ المنتج'; });
      return;
    }
    if (widget.hasRecipes) {
      try {
        await widget.repo.setRecipe(id, recipe);
      } catch (e) {
        // the product itself is saved; say exactly what did not happen
        if (mounted) setState(() { busy = false; err = 'اتحفظ المنتج لكن الوصفة ما اتحفظتش: ${e is String ? e : 'حاول تاني'}'; });
        return;
      }
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final mats = widget.data.mats.where((m) => m['active'] == true || lines.any((l) => l.materialId == m['id'])).toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.item == null ? 'منتج جديد' : 'تعديل المنتج')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name, maxLength: 80, decoration: const InputDecoration(labelText: 'اسم المنتج', counterText: '', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'السعر (جنيه)', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        DropdownButtonFormField<String?>(
          initialValue: category,
          decoration: const InputDecoration(labelText: 'التصنيف', border: OutlineInputBorder()),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('بدون تصنيف')),
            for (final x in widget.data.cats) DropdownMenuItem<String?>(value: x['id'] as String, child: Text('${x['name']}')),
          ],
          onChanged: (v) => setState(() => category = v),
        ),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: active, title: const Text('متاح للطلب'), onChanged: (v) => setState(() => active = v)),
        if (!widget.hasRecipes) ...[
          const Divider(height: 28),
          const ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.lock_outline), title: Text('الوصفات غير متاحة في باقتك الحالية'), subtitle: Text('وحدة الوصفات ضمن باقة التشغيل. تواصل مع الدعم لتفعيلها.')),
        ],
        if (widget.hasRecipes) ...[
          const Divider(height: 28),
          Text('الوصفة (المكوّنات)', style: Theme.of(context).textTheme.titleMedium),
          const Padding(
            padding: EdgeInsets.only(top: 4, bottom: 10),
            child: Text('الكمية لكل وحدة واحدة من المنتج. بتتخصم من المخزون لما التحضير يبدأ. لو رصيد أي مكوّن مش كفاية، بدء التحضير بيتمنع لحد ما تزوّد الرصيد.', style: TextStyle(color: Ds.muted, fontSize: 12)),
          ),
          if (widget.data.mats.isEmpty)
            const Text('لسه مفيش مواد خام. ضيفها من تبويب «المواد الخام» الأول، وبعدين ارجع هنا.', style: TextStyle(color: Ds.warn)),
          for (var i = 0; i < lines.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  flex: 5,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: lines[i].materialId,
                    decoration: const InputDecoration(labelText: 'المادة الخام', isDense: true, border: OutlineInputBorder()),
                    items: [for (final m in mats) DropdownMenuItem(value: m['id'] as String, child: Text('${m['name']}', overflow: TextOverflow.ellipsis))],
                    onChanged: (v) => setState(() => lines[i].materialId = v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: TextField(
                    controller: lines[i].qty,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'الكمية', suffixText: unitNames[_mat(lines[i].materialId)?['unit']] ?? '', isDense: true, border: const OutlineInputBorder()),
                  ),
                ),
                IconButton(onPressed: () => setState(() { lines.removeAt(i).qty.dispose(); }), icon: const Icon(Icons.delete_outline), tooltip: 'حذف المكوّن'),
              ]),
            ),
          if (widget.data.mats.isNotEmpty)
            Align(alignment: AlignmentDirectional.centerStart, child: OutlinedButton.icon(onPressed: lines.length >= 40 ? null : () => setState(() => lines.add(_Line(null, ''))), icon: const Icon(Icons.add), label: const Text('إضافة مكوّن'))),
        ],
        if (err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(err!, style: const TextStyle(color: Ds.danger))),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: busy ? null : _save,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          child: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('حفظ'),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ categories

class _CategoriesView extends StatelessWidget {
  const _CategoriesView({required this.repo, required this.tenantId, required this.data, required this.reload});
  final Repo repo;
  final String tenantId;
  final _Data data;
  final VoidCallback reload;

  Future<void> _edit(BuildContext context, Rec? cat) async {
    final name = TextEditingController(text: cat == null ? '' : '${cat['name']}');
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(cat == null ? 'تصنيف جديد' : 'تعديل التصنيف'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, maxLength: 60, autofocus: true, decoration: const InputDecoration(labelText: 'اسم التصنيف', counterText: '')),
            if (err != null) Text(err!, style: const TextStyle(color: Ds.danger)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().isEmpty) { set(() => err = 'اكتب اسم التصنيف'); return; }
                try {
                  await repo.saveCategory(tenantId, cat?['id'] as String?, name.text.trim());
                  if (ctx.mounted) Navigator.pop(ctx);
                  reload();
                } catch (e) {
                  set(() => err = e is String ? e : 'تعذر حفظ التصنيف');
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, Rec cat, int count) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حذف تصنيف «${cat['name']}»؟'),
        content: Text(count == 0 ? 'التصنيف فاضي.' : 'الـ$count منتج جواه هيفضلوا موجودين وهيظهروا تحت «أخرى».'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف'))],
      ),
    );
    if (ok == true && context.mounted) await guarded(context, () => repo.deleteCategory(cat['id'] as String), reload);
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [
          Expanded(child: Text('التصنيفات', style: Theme.of(context).textTheme.titleMedium)),
          FilledButton.icon(onPressed: () => _edit(context, null), icon: const Icon(Icons.add), label: const Text('تصنيف')),
        ]),
        const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('التصنيفات بتقسّم شاشة الطلب وقائمة المنتجات (مثلًا: مشروبات ساخنة، مخبوزات).', style: TextStyle(color: Ds.muted, fontSize: 12))),
        if (data.cats.isEmpty) const Empty('لسه مفيش تصنيفات'),
        for (final c in data.cats)
          Reveal(child: Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Mono('${c['name']}'),
              title: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${data.menu.where((m) => m['category_id'] == c['id']).length} منتج'),
              onTap: () => _edit(context, c),
              trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'حذف التصنيف', onPressed: () => _delete(context, c, data.menu.where((m) => m['category_id'] == c['id']).length)),
            ),
          )),
      ]);
}

// ------------------------------------------------------------------ raw materials

const _reasonText = {'initial': 'رصيد افتتاحي', 'purchase': 'استلام', 'adjust': 'تسوية جرد', 'sale': 'بدء تحضير طلب'};

class _MaterialsView extends StatelessWidget {
  const _MaterialsView({required this.repo, required this.tenantId, required this.data, required this.reload});
  final Repo repo;
  final String tenantId;
  final _Data data;
  final VoidCallback reload;

  Future<void> _newMaterial(BuildContext context) async {
    final name = TextEditingController(), minS = TextEditingController(text: '0'), open = TextEditingController();
    var unit = 'g';
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('مادة خام جديدة'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, maxLength: 80, autofocus: true, decoration: const InputDecoration(labelText: 'الاسم (مثلًا: بن، لبن، دقيق)', counterText: '')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: unit,
                decoration: const InputDecoration(labelText: 'وحدة القياس (مش بتتغير بعدين)'),
                items: [for (final u in unitNames.entries) DropdownMenuItem(value: u.key, child: Text(u.value))],
                onChanged: (v) => set(() => unit = v ?? 'g'),
              ),
              TextField(controller: open, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'الرصيد الحالي (اختياري) بال${unitNames[unit]}')),
              TextField(controller: minS, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'حد التنبيه بال${unitNames[unit]}')),
              if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: Ds.danger))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final m = num.tryParse(minS.text.trim().replaceAll(',', '.'));
                final o = open.text.trim().isEmpty ? 0 : num.tryParse(open.text.trim().replaceAll(',', '.'));
                if (name.text.trim().isEmpty) { set(() => err = 'اكتب اسم المادة'); return; }
                if (m == null || m < 0 || o == null || o < 0) { set(() => err = 'الكميات لازم تكون أرقام صفر أو أكتر'); return; }
                try {
                  final id = await repo.saveMaterial(tenantId, null, name.text.trim(), unit, m, true);
                  if (o > 0) {
                    try {
                      await repo.adjustStock(id, o, 'initial', null);
                    } catch (_) {
                      if (ctx.mounted) Navigator.pop(ctx);
                      reload();
                      if (context.mounted) toast(context, 'اتضافت المادة لكن الرصيد الافتتاحي ما اتسجلش، سجّله بـ«استلام»');
                      return;
                    }
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  reload();
                } catch (e) {
                  set(() => err = e is String ? e : 'تعذر حفظ المادة الخام');
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mats = data.mats;
    final low = mats.where(isLow).toList();
    return ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [
        Expanded(child: Text('المواد الخام', style: Theme.of(context).textTheme.titleMedium)),
        FilledButton.icon(onPressed: () => _newMaterial(context), icon: const Icon(Icons.add), label: const Text('مادة خام')),
      ]),
      const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('سجّل الاستلام والجرد من هنا. الرصيد بيتخصم تلقائيًا عند بدء تحضير الطلب (لو الوصفات مفعّلة في باقتك)، ومبيرجعش لو الطلب اتلغى بعد بدء التحضير.', style: TextStyle(color: Ds.muted, fontSize: 12))),
      if (low.isNotEmpty)
        Card(
          color: Ds.warnSoft,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard), side: BorderSide(color: Ds.warn.withValues(alpha: .3))),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              const Icon(Icons.warning_amber_rounded, color: Ds.warn),
              const SizedBox(width: 10),
              Expanded(child: Text('${low.length} مادة وصلت لحد التنبيه أو أقل: ${low.take(3).map((m) => m['name']).join('، ')}${low.length > 3 ? '...' : ''}', style: const TextStyle(color: Ds.warn, fontWeight: FontWeight.w700, height: 1.5))),
            ]),
          ),
        ),
      if (mats.isEmpty) const Empty('لسه مفيش مواد خام'),
      for (final m in mats)
        Reveal(child: Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: Mono('${m['name']}'),
            title: Text('${m['name']}', style: TextStyle(fontWeight: FontWeight.w600, color: m['active'] == true ? null : Ds.muted)),
            subtitle: Text('حد التنبيه ${stockText(m['min_stock'] as num, m['unit'] as String)}${m['active'] == true ? '' : '  •  متوقفة'}'),
            trailing: _StockBadge(m),
            onTap: () => _openMaterial(context, m),
          ),
        )),
    ]);
  }

  void _openMaterial(BuildContext context, Rec m) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => _MaterialSheet(repo: repo, tenantId: tenantId, material: m, onChanged: reload),
      );
}

class _StockBadge extends StatelessWidget {
  const _StockBadge(this.m);
  final Rec m;
  @override
  Widget build(BuildContext context) {
    final s = m['stock'] as num;
    final empty = s <= 0;
    final low = isLow(m);
    final color = empty ? Ds.danger : low ? Ds.warn : Ds.success;
    return Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text(stockText(s, m['unit'] as String), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: color)),
      if (empty) Text('ناقص', style: TextStyle(color: color, fontSize: 11)) else if (low) Text('قليل', style: TextStyle(color: color, fontSize: 11)),
    ]);
  }
}

class _MaterialSheet extends StatefulWidget {
  const _MaterialSheet({required this.repo, required this.tenantId, required this.material, required this.onChanged});
  final Repo repo;
  final String tenantId;
  final Rec material;
  final VoidCallback onChanged;
  @override
  State<_MaterialSheet> createState() => _MaterialSheetState();
}

class _MaterialSheetState extends State<_MaterialSheet> {
  late Rec m = widget.material;
  late Future<List<Rec>> movesF = widget.repo.stockMovements(m['id'] as String);

  Future<void> _refresh() async {
    final all = await widget.repo.materials(widget.tenantId);
    final fresh = all.where((x) => x['id'] == m['id']).toList();
    if (!mounted) return;
    setState(() { if (fresh.isNotEmpty) m = fresh.first; movesF = widget.repo.stockMovements(m['id'] as String); });
    widget.onChanged();
  }

  Future<void> _receive() async {
    final unit = m['unit'] as String;
    final qty = TextEditingController(), note = TextEditingController();
    // buying in kg or litres is natural; the stock itself is kept in grams / millilitres
    final big = unit == 'g' ? ('كجم', 1000) : unit == 'ml' ? ('لتر', 1000) : null;
    var useBig = false;
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('استلام ${m['name']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: qty, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'الكمية المستلمة', suffixText: useBig ? big!.$1 : unitNames[unit])),
            if (big != null) SwitchListTile(contentPadding: EdgeInsets.zero, value: useBig, title: Text('الكمية بال${big.$1}'), onChanged: (v) => set(() => useBig = v)),
            TextField(controller: note, maxLength: 200, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)', counterText: '')),
            if (err != null) Text(err!, style: const TextStyle(color: Ds.danger)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final v = num.tryParse(qty.text.trim().replaceAll(',', '.'));
                if (v == null || v <= 0) { set(() => err = 'اكتب كمية أكبر من صفر'); return; }
                Navigator.pop(ctx, true);
              },
              child: const Text('تسجيل الاستلام'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final v = num.parse(qty.text.trim().replaceAll(',', '.')) * (useBig ? big!.$2 : 1);
    await guarded(context, () async { await widget.repo.adjustStock(m['id'] as String, v, 'purchase', note.text); }, _refresh);
  }

  Future<void> _count() async {
    final unit = m['unit'] as String;
    final qty = TextEditingController(text: qtyText(m['stock'] as num)), note = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('جرد ${m['name']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('الرصيد في النظام: ${stockText(m['stock'] as num, unit)}', style: const TextStyle(color: Ds.muted)),
            TextField(controller: qty, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'الكمية الفعلية الموجودة', suffixText: unitNames[unit])),
            TextField(controller: note, maxLength: 200, decoration: const InputDecoration(labelText: 'السبب (اختياري)', counterText: '')),
            if (err != null) Text(err!, style: const TextStyle(color: Ds.danger)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final v = num.tryParse(qty.text.trim().replaceAll(',', '.'));
                if (v == null || v < 0) { set(() => err = 'اكتب الكمية الفعلية (صفر أو أكتر)'); return; }
                if (v == (m['stock'] as num)) { set(() => err = 'نفس الرصيد الحالي، مفيش تغيير'); return; }
                Navigator.pop(ctx, true);
              },
              child: const Text('تسوية'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final delta = num.parse(qty.text.trim().replaceAll(',', '.')) - (m['stock'] as num);
    await guarded(context, () async { await widget.repo.adjustStock(m['id'] as String, delta, 'adjust', note.text.trim().isEmpty ? 'جرد' : note.text); }, _refresh);
  }

  Future<void> _editInfo() async {
    final name = TextEditingController(text: '${m['name']}');
    final minS = TextEditingController(text: qtyText(m['min_stock'] as num));
    var active = m['active'] == true;
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('تعديل المادة الخام'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, maxLength: 80, decoration: const InputDecoration(labelText: 'الاسم', counterText: '')),
            TextField(controller: minS, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'حد التنبيه', suffixText: unitNames[m['unit']])),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: active, title: const Text('مستخدمة'), onChanged: (v) => set(() => active = v)),
            if (err != null) Text(err!, style: const TextStyle(color: Ds.danger)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final v = num.tryParse(minS.text.trim().replaceAll(',', '.'));
                if (name.text.trim().isEmpty) { set(() => err = 'اكتب اسم المادة'); return; }
                if (v == null || v < 0) { set(() => err = 'حد التنبيه لازم يكون صفر أو أكتر'); return; }
                try {
                  await widget.repo.saveMaterial(widget.tenantId, m['id'] as String, name.text.trim(), m['unit'] as String, v, active);
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  set(() => err = e is String ? e : 'تعذر الحفظ');
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final unit = m['unit'] as String;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('${m['name']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
              IconButton(onPressed: _editInfo, icon: const Icon(Icons.edit_outlined), tooltip: 'تعديل'),
            ]),
            Text(stockText(m['stock'] as num, unit), style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: (m['stock'] as num) <= 0 ? Ds.danger : isLow(m) ? Ds.warn : null)),
            Text('حد التنبيه ${stockText(m['min_stock'] as num, unit)}', style: const TextStyle(color: Ds.muted)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: FilledButton.icon(onPressed: _receive, icon: const Icon(Icons.add_box_outlined), label: const Text('استلام'))),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton.icon(onPressed: _count, icon: const Icon(Icons.fact_check_outlined), label: const Text('جرد'))),
            ]),
            const SizedBox(height: 12),
            const Text('آخر الحركات', style: TextStyle(color: Ds.muted)),
            Flexible(
              child: FutureBuilder<List<Rec>>(
                future: movesF,
                builder: (c, s) {
                  if (s.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
                  if (s.hasError) return const Empty('تعذر تحميل الحركات');
                  final list = s.data!;
                  if (list.isEmpty) return const Padding(padding: EdgeInsets.all(16), child: Text('لسه مفيش حركات'));
                  return ListView(shrinkWrap: true, children: [
                    for (final x in list)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${_reasonText[x['reason']] ?? x['reason']}${(x['note'] ?? '').toString().isEmpty ? '' : '  •  ${x['note']}'}'),
                        subtitle: Text(_when(x['created_at'] as String?)),
                        trailing: Text('${(x['delta'] as num) > 0 ? '+' : ''}${qtyText(x['delta'] as num)}', style: TextStyle(fontWeight: FontWeight.bold, color: (x['delta'] as num) > 0 ? Ds.success : Ds.danger)),
                      ),
                  ]);
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  static String _when(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.day}/${d.month}  ${two(d.hour)}:${two(d.minute)}';
  }
}

/// One-line segment label that shrinks instead of wrapping on 320px screens.
class _SegLabel extends StatelessWidget {
  const _SegLabel(this.t);
  final String t;
  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1, softWrap: false));
}
