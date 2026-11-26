import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../logic/catalog.dart';
import 'common.dart';
import '../theme.dart';

/// Taking an order: search, category chips, products grouped by category, and a cart that opens as a sheet.
/// The server owns prices, numbering and stock; this screen only builds the lines.
class NewOrderTab extends StatefulWidget {
  const NewOrderTab({super.key, required this.repo, required this.tenantId, required this.hasRecipes, required this.onCreated, required this.menuStamp});
  final Repo repo;
  final String tenantId;
  final bool hasRecipes;
  /// Refreshes the kitchen and cashier lists right away (realtime also does it, but must not be the only path).
  final VoidCallback onCreated;
  final int menuStamp;
  @override
  State<NewOrderTab> createState() => _NewOrderTabState();
}

class _MenuData {
  const _MenuData(this.menu, this.cats, this.recipes, this.materials);
  final List<Rec> menu, cats, recipes;
  final Map<String, Rec> materials;
}

class _NewOrderTabState extends State<NewOrderTab> {
  final cart = Cart();
  final table = TextEditingController();
  final note = TextEditingController();
  final search = TextEditingController();
  String? categoryId; // null = all
  String query = '';
  bool busy = false;
  late Future<_MenuData> dataF = _load();
  // One key per order attempt: a retry or double tap after a network failure returns the same order.
  // It changes whenever the cart or the fields change, so an edited order is never mistaken for the old one.
  String? attemptKey;

  Future<_MenuData> _load() async {
    final r = widget.repo, t = widget.tenantId;
    final menu = await r.menu(t);
    final cats = await r.categories(t);
    var recipes = <Rec>[];
    var mats = <String, Rec>{};
    if (widget.hasRecipes) {
      // stock hints are a convenience: if they fail to load the screen still works
      try {
        recipes = await r.recipes(t);
        mats = {for (final m in await r.materials(t)) m['id'] as String: m};
      } catch (_) {}
    }
    return _MenuData(menu, cats, recipes, mats);
  }

  @override
  void initState() {
    super.initState();
    table.addListener(_edited);
    note.addListener(_edited);
  }

  void _edited() => attemptKey = null;

  void _reload() => setState(() { dataF = _load(); });

  @override
  void didUpdateWidget(NewOrderTab old) {
    super.didUpdateWidget(old);
    if (old.menuStamp != widget.menuStamp) _reload();
  }

  static String _newKey() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  @override
  void dispose() {
    table.dispose();
    note.dispose();
    search.dispose();
    super.dispose();
  }

  Future<bool> _submit() async {
    if (busy || cart.isEmpty) return false;
    setState(() => busy = true);
    try {
      final key = attemptKey ??= _newKey();
      final r = await widget.repo.createOrder(widget.tenantId, table.text, note.text, cart.toLines(), key);
      if (!mounted) return true;
      setState(() { cart.clear(); table.clear(); note.clear(); attemptKey = null; });
      widget.onCreated();
      toast(context, 'تم تسجيل الطلب رقم ${r['number']}  •  ${money(r['total'] as num)} ج');
      _reload(); // stock changed
      return true;
    } catch (e) {
      if (!mounted) return false;
      toast(context, e is String ? e : 'تعذر تسجيل الطلب، حاول تاني');
      _reload(); // the menu or a price may have changed under us
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _add(String id) {
    attemptKey = null;
    if (!cart.add(id)) toast(context, 'وصلت للحد الأقصى للصنف ده');
    setState(() {});
  }

  void _remove(String id) => setState(() { attemptKey = null; cart.remove(id); });

  Future<void> _openCart(_MenuData d) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheet) => _CartSheet(
            cart: cart,
            menu: {for (final m in d.menu) m['id'] as String: m},
            table: table,
            note: note,
            busy: busy,
            onAdd: (id) { _add(id); setSheet(() {}); },
            onRemove: (id) { _remove(id); setSheet(() {}); if (cart.isEmpty && ctx.mounted) Navigator.pop(ctx); },
            onClear: () { setState(() { attemptKey = null; cart.clear(); }); Navigator.pop(ctx); },
            onSubmit: () async {
              setSheet(() {});
              final ok = await _submit();
              if (ctx.mounted) { if (ok) { Navigator.pop(ctx); } else { setSheet(() {}); } }
            },
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_MenuData>(
      future: dataF,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (s.hasError) return Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Empty('تعذر تحميل القائمة'), TextButton(onPressed: _reload, child: const Text('حاول تاني'))]);
        final d = s.data!;
        final active = d.menu.where((m) => m['active'] == true).toList();
        final price = {for (final m in active) m['id'] as String: m['price'] as num};
        cart.retainOnly(price.keys.toSet());
        if (active.isEmpty) return const Empty('القائمة فاضية. ضيف منتجات من تبويب «القائمة» الأول.');
        // a deleted category must not leave the screen filtered to nothing
        final catIds = {for (final x in d.cats) x['id'] as String};
        if (categoryId != null && categoryId != uncategorisedId && !catIds.contains(categoryId)) categoryId = null;
        final sections = buildSections(active, d.cats, categoryId: categoryId, query: query);
        final hasOther = active.any((m) => !catIds.contains(m['category_id']));
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: TextField(
              controller: search,
              onChanged: (v) => setState(() => query = v),
              decoration: InputDecoration(
                hintText: 'ابحث عن منتج',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: query.isEmpty ? null : IconButton(icon: const Icon(Icons.close), tooltip: 'مسح البحث', onPressed: () => setState(() { search.clear(); query = ''; })),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: const BorderSide(color: Ds.line)),
              ),
            ),
          ),
          if (d.cats.isNotEmpty)
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                children: [
                  _CatChip('الكل', categoryId == null, () => setState(() => categoryId = null)),
                  for (final x in d.cats) _CatChip('${x['name']}', categoryId == x['id'], () => setState(() => categoryId = x['id'] as String)),
                  if (hasOther) _CatChip('أخرى', categoryId == uncategorisedId, () => setState(() => categoryId = uncategorisedId)),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async { _reload(); await dataF; },
              child: sections.isEmpty
                  ? ListView(children: const [Padding(padding: EdgeInsets.only(top: 60), child: Empty('مفيش منتجات مطابقة'))])
                  : CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        for (final sec in sections) ...[
                          if (sections.length > 1 || d.cats.isNotEmpty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                                child: Row(children: [
                                  Text(sec.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Ds.primaryDark)),
                                  const SizedBox(width: 8),
                                  Text('${sec.items.length}', style: const TextStyle(color: Ds.muted, fontSize: 12)),
                                  const SizedBox(width: 10),
                                  const Expanded(child: Divider()),
                                ]),
                              ),
                            ),
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                            sliver: SliverGrid(
                              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 190, mainAxisExtent: 132, crossAxisSpacing: 10, mainAxisSpacing: 10),
                              delegate: SliverChildBuilderDelegate(
                                (_, i) {
                                  final m = sec.items[i];
                                  final id = m['id'] as String;
                                  return Reveal(index: i, child: _MenuTile(
                                    name: '${m['name']}', price: m['price'] as num, qty: cart.qtyOf(id),
                                    lowStock: hasShortage(id, d.recipes, d.materials),
                                    onAdd: () => _add(id), onRemove: () => _remove(id),
                                  ));
                                },
                                childCount: sec.items.length,
                              ),
                            ),
                          ),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 12)),
                      ],
                    ),
            ),
          ),
          _CartBar(cart: cart, price: price, busy: busy, onOpen: () => _openCart(d)),
        ]);
      },
    );
  }
}

class _CatChip extends StatelessWidget {
  const _CatChip(this.label, this.selected, this.onTap);
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)), selected: selected, showCheckmark: false, labelStyle: TextStyle(fontWeight: FontWeight.w700, color: selected ? Colors.white : Ds.ink), onSelected: (_) => onTap(), visualDensity: VisualDensity.compact),
      );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.name, required this.price, required this.qty, required this.lowStock, required this.onAdd, required this.onRemove});
  final String name;
  final num price;
  final int qty;
  final bool lowStock;
  final VoidCallback onAdd, onRemove;
  @override
  Widget build(BuildContext context) {
    final sel = qty > 0;
    return AnimatedContainer(
      duration: Ds.fast,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: sel ? Ds.primarySoft : Ds.card,
        borderRadius: BorderRadius.circular(Ds.rCard),
        border: Border.all(color: sel ? Ds.primary : Ds.line, width: sel ? 2 : 1),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(Ds.rCard),
          onTap: onAdd,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.3)),
              if (lowStock) Container(margin: const EdgeInsets.only(top: 2), padding: const EdgeInsets.symmetric(horizontal: 6), decoration: BoxDecoration(color: Ds.warnSoft, borderRadius: BorderRadius.circular(8)), child: const Text('مخزون ناقص', style: TextStyle(color: Ds.warn, fontSize: 11, fontWeight: FontWeight.w700))),
              const Spacer(),
              Row(children: [
                Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: FittedBox(fit: BoxFit.scaleDown, child: Text('${money(price)} ج', style: const TextStyle(color: Ds.primaryDark, fontWeight: FontWeight.w800, fontSize: 16))))),
                if (!sel) Container(width: 30, height: 30, decoration: const BoxDecoration(color: Ds.primary, shape: BoxShape.circle), child: const Icon(Icons.add, size: 20, color: Colors.white)),
              ]),
              if (sel) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                InkWell(onTap: onRemove, borderRadius: BorderRadius.circular(18), child: const Padding(padding: EdgeInsets.all(3), child: Icon(Icons.remove_circle_outline, size: 30, color: Ds.primaryDark))),
                Text('$qty', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                InkWell(onTap: onAdd, borderRadius: BorderRadius.circular(18), child: const Padding(padding: EdgeInsets.all(3), child: Icon(Icons.add_circle, size: 30, color: Ds.primary))),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _CartBar extends StatelessWidget {
  const _CartBar({required this.cart, required this.price, required this.busy, required this.onOpen});
  final Cart cart;
  final Map<String, num> price;
  final bool busy;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Material(
        elevation: 10,
        shadowColor: Ds.ink.withValues(alpha: .25),
        color: Ds.card,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(children: [
              Expanded(
                child: cart.isEmpty
                    ? const Text('اضغط على المنتج لإضافته للطلب', style: TextStyle(color: Ds.muted))
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text('${cart.itemCount} صنف', style: const TextStyle(color: Ds.muted, fontSize: 12)),
                        AnimatedSwitcher(duration: Ds.fast, transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)), child: Text('${money(cart.total(price))} ج', key: ValueKey(cart.total(price)), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22, color: Ds.primaryDark))),
                      ]),
              ),
              FilledButton.icon(
                onPressed: cart.isEmpty || busy ? null : onOpen,
                icon: const Icon(Icons.shopping_bag_outlined),
                label: const Text('مراجعة الطلب'),
                style: FilledButton.styleFrom(minimumSize: const Size(150, 52)),
              ),
            ]),
          ),
        ),
      );
}

class _CartSheet extends StatelessWidget {
  const _CartSheet({required this.cart, required this.menu, required this.table, required this.note, required this.busy, required this.onAdd, required this.onRemove, required this.onClear, required this.onSubmit});
  final Cart cart;
  final Map<String, Rec> menu;
  final TextEditingController table, note;
  final bool busy;
  final void Function(String) onAdd, onRemove;
  final VoidCallback onClear, onSubmit;
  @override
  Widget build(BuildContext context) {
    final ids = menu.keys.where((id) => cart.qtyOf(id) > 0).toList();
    final price = {for (final e in menu.entries) e.key: e.value['price'] as num};
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Expanded(child: Text('الطلب الحالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
                TextButton.icon(onPressed: onClear, icon: const Icon(Icons.delete_outline), label: const Text('مسح الطلب')),
              ]),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final id in ids)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${menu[id]!['name']}'),
                      subtitle: Text('${money(price[id]!)} ج  ×  ${cart.qtyOf(id)}  =  ${money(price[id]! * cart.qtyOf(id))} ج'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(onPressed: () => onRemove(id), icon: const Icon(Icons.remove_circle_outline), tooltip: 'تقليل'),
                        SizedBox(width: 24, child: Text('${cart.qtyOf(id)}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                        IconButton(onPressed: () => onAdd(id), icon: const Icon(Icons.add_circle), tooltip: 'زيادة'),
                      ]),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Row(children: [
                SizedBox(width: 110, child: TextField(controller: table, maxLength: 40, decoration: const InputDecoration(labelText: 'طاولة', isDense: true, counterText: '', border: OutlineInputBorder()))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: note, maxLength: 200, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)', isDense: true, counterText: '', border: OutlineInputBorder()))),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                const Text('الإجمالي', style: TextStyle(color: Ds.muted, fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('${money(cart.total(price))} ج', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 24, color: Ds.primaryDark)))),
              ]),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: cart.isEmpty || busy ? null : onSubmit,
                icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
                label: const Text('تسجيل الطلب'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
