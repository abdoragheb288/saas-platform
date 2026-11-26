import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import 'supermarket_pack.dart';
import '../logic/catalog.dart';
import 'common.dart';
import '../theme.dart';
import '../features.dart';
import '../data/offline_store.dart';
import '../logic/offline_queue.dart';
import 'offline_banner.dart';

/// Taking an order: search, category chips, products grouped by category, and a cart that opens as a sheet.
/// The server owns prices, numbering and stock; this screen only builds the lines.
class NewOrderTab extends StatefulWidget {
  const NewOrderTab({super.key, required this.repo, required this.tenantId, required this.hasRecipes, required this.onCreated, required this.menuStamp, this.queue});
  final Repo repo;
  /// Offline queue (defaults to this device's). Tests pass their own.
  final OfflineQueue? queue;
  final String tenantId;
  final bool hasRecipes;
  /// Refreshes the kitchen and cashier lists right away (realtime also does it, but must not be the only path).
  final VoidCallback onCreated;
  final int menuStamp;
  @override
  State<NewOrderTab> createState() => _NewOrderTabState();
}

class _MenuData {
  const _MenuData(this.menu, this.cats, this.recipes, this.materials, [this.variants = const [], this.modifiers = const []]);
  final List<Rec> menu, cats, recipes, variants, modifiers;

  /// Active variants of one product (empty = sold at its own price).
  List<Rec> variantsOf(String itemId) => [for (final v in variants) if (v['menu_item_id'] == itemId && v['active'] == true) v];

  /// Menu entries for the cart sheet: products plus one synthetic entry per variant, keyed like the cart lines.
  Map<String, Rec> cartMenu(Cart cart) => {
        for (final m in menu) m['id'] as String: m,
        for (final v in variants)
          for (final m in menu)
            if (m['id'] == v['menu_item_id']) Cart.lineKey(m['id'] as String, v['id'] as String): {'name': '${m['name']} - ${v['name']}', 'price': v['price']},
        for (final k in cart.keys)
          if (Cart.modsOf(k).isNotEmpty) k: _withMods(k),
      };

  Rec _withMods(String k) {
    final base = cartMenuBase(Cart.baseKey(k));
    final ms = [for (final id in Cart.modsOf(k)) ...modifiers.where((m) => m['id'] == id)];
    return {
      'name': '${base['name']} + ${ms.map((m) => m['name']).join(' + ')}',
      'price': (base['price'] as num) + ms.fold<num>(0, (a, m) => a + (m['price'] as num)),
    };
  }

  Rec cartMenuBase(String key) {
    final i = Cart.itemOf(key), v = Cart.variantOf(key);
    final m = menu.firstWhere((x) => x['id'] == i, orElse: () => <String, dynamic>{'name': '', 'price': 0});
    if (v == null) return m;
    final vr = variants.firstWhere((x) => x['id'] == v, orElse: () => <String, dynamic>{'name': '', 'price': m['price']});
    return {'name': '${m['name']} - ${vr['name']}', 'price': vr['price']};
  }
  final Map<String, Rec> materials;
}

class _NewOrderTabState extends State<NewOrderTab> {
  late final OfflineQueue queue = widget.queue ?? OfflineQueue(OfflineStore.device());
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
  final cartKey = GlobalKey();
  Offset? lastTap;

  Future<_MenuData> _load() async {
    final r = widget.repo, t = widget.tenantId;
    final variantsOn = Features.of(context).on('variants'), modsOn = Features.of(context).on('modifiers');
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
    var variants = <Rec>[];
    if (variantsOn) { try { variants = await r.variants(t); } catch (_) {} }
    var mods = <Rec>[];
    if (modsOn) { try { mods = [for (final m in await r.modifiers(t)) if (m['active'] == true) m]; } catch (_) {} }
    return _MenuData(menu, cats, recipes, mats, variants, mods);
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
      showSuccessCheck(context, label: 'طلب #${r['number']}');
      _reload(); // stock changed
      return true;
    } catch (e) {
      if (!mounted) return false;
      if (e == kNetworkDown && Features.of(context).on('offline') && attemptKey != null) {
        // network is down: keep the order on this device with its key, it is sent when the connection is back
        queue.add(widget.tenantId, attemptKey!, table.text, note.text, cart.toLines());
        setState(() { cart.clear(); table.clear(); note.clear(); attemptKey = null; });
        toast(context, 'مفيش نت. الطلب اتحفظ على الجهاز وهيتبعت لوحده');
        return true;
      }
      toast(context, e is String ? e : 'تعذر تسجيل الطلب، حاول تاني');
      _reload(); // the menu or a price may have changed under us
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _add(String id) {
    attemptKey = null;
    final added = cart.add(id);
    if (!added) toast(context, 'وصلت للحد الأقصى للصنف ده');
    final from = lastTap;
    lastTap = null;
    final box = cartKey.currentContext?.findRenderObject();
    if (added && from != null && box is RenderBox && box.attached) {
      // flight target: the cart icon at the start edge of the bar
      final r = box.localToGlobal(Offset.zero) & box.size;
      flyDot(context, from, Offset(Directionality.of(context) == TextDirection.rtl ? r.right - 46 : r.left + 46, r.center.dy));
    }
    setState(() {});
  }

  /// A product with sizes/flavours: pick one, the cart line is that variant.
  Future<void> _pickVariant(Rec m, List<Rec> vs) async {
    final picked = await showModalBottomSheet<Rec>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${m['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19)),
            const SizedBox(height: 4),
            const Text('اختار الحجم أو النوع', style: TextStyle(color: Ds.muted, fontSize: 13)),
            const SizedBox(height: 10),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final v in vs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Pressable(
                      onTap: () => Navigator.pop(ctx, v),
                      scale: .98,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(color: Ds.bg, borderRadius: BorderRadius.circular(16)),
                        child: Row(children: [
                          Expanded(child: Text('${v['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
                          Text('${money(v['price'] as num)} ج', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: Ds.primaryDark)),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
    if (picked != null && mounted) _add(Cart.lineKey(m['id'] as String, picked['id'] as String));
  }

  /// A product with add-ons (and maybe sizes): choose the size, tick the add-ons, add one line.
  Future<void> _pickOptions(Rec m, List<Rec> vs, List<Rec> mods) async {
    String? vid = vs.isEmpty ? null : vs.first['id'] as String;
    final chosen = <String>{};
    final key = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final base = vid == null ? m['price'] as num : vs.firstWhere((v) => v['id'] == vid)['price'] as num;
        final extra = mods.where((x) => chosen.contains(x['id'])).fold<num>(0, (a, x) => a + (x['price'] as num));
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${m['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19)),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  if (vs.isNotEmpty) ...[
                    const Text('الحجم أو النوع', style: TextStyle(color: Ds.muted, fontSize: 13)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final v in vs)
                        ChoiceChip(label: Text('${v['name']}  ${money(v['price'] as num)} ج'), selected: vid == v['id'], onSelected: (_) => set(() => vid = v['id'] as String)),
                    ]),
                    const SizedBox(height: 12),
                  ],
                  const Text('إضافات', style: TextStyle(color: Ds.muted, fontSize: 13)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final x in mods)
                      FilterChip(
                        label: Text('${x['name']}${(x['price'] as num) > 0 ? '  +${money(x['price'] as num)} ج' : ''}'),
                        selected: chosen.contains(x['id']),
                        onSelected: (on) => set(() { if (on) { if (chosen.length < 8) chosen.add(x['id'] as String); } else { chosen.remove(x['id']); } }),
                      ),
                  ]),
                ]),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, Cart.lineKey(m['id'] as String, vid, chosen.toList())),
                child: Text('إضافة  ${money(base + extra)} ج'),
              ),
            ]),
          ),
        );
      }),
    );
    if (key != null && mounted) _add(key);
  }

  void _remove(String id) => setState(() { attemptKey = null; cart.remove(id); });

  Future<void> _openCart(_MenuData d) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        sheetAnimationStyle: const AnimationStyle(duration: Duration(milliseconds: 340), reverseDuration: Duration(milliseconds: 220), curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheet) => _CartSheet(
            cart: cart,
            menu: d.cartMenu(cart),
            table: table,
            note: note,
            busy: busy,
            onAdd: (id) { _add(id); setSheet(() {}); },
            onRemove: (id) { _remove(id); setSheet(() {}); if (cart.isEmpty && ctx.mounted) Navigator.pop(ctx); },
            onClear: () { setState(() { attemptKey = null; cart.clear(); }); Navigator.pop(ctx); },
            onHold: Features.of(context).on('hold_cart') ? () async {
              final held = await holdCartDialog(ctx, widget.repo, widget.tenantId, cart.snapshot(), table.text.trim());
              if (held) { setState(() { attemptKey = null; cart.clear(); table.clear(); note.clear(); }); if (ctx.mounted) Navigator.pop(ctx); }
            } : null,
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
        if (s.connectionState != ConnectionState.done) return const _GridSkel();
        if (s.hasError) return Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Empty('تعذر تحميل القائمة'), TextButton(onPressed: _reload, child: const Text('حاول تاني'))]);
        final d = s.data!;
        final active = d.menu.where((m) => m['active'] == true).toList();
        final price = {
          for (final m in active) m['id'] as String: m['price'] as num,
          for (final m in active) for (final v in d.variantsOf(m['id'] as String)) Cart.lineKey(m['id'] as String, v['id'] as String): v['price'] as num,
        };
        cart.modPrice = {for (final m in d.modifiers) m['id'] as String: m['price'] as num};
        cart.retainOnly(price.keys.toSet());
        if (active.isEmpty) return const Empty('القائمة فاضية. ضيف منتجات من تبويب «القائمة» الأول.');
        // a deleted category must not leave the screen filtered to nothing
        final catIds = {for (final x in d.cats) x['id'] as String};
        if (categoryId != null && categoryId != uncategorisedId && !catIds.contains(categoryId)) categoryId = null;
        final sections = buildSections(active, d.cats, categoryId: categoryId, query: query);
        final hasOther = active.any((m) => !catIds.contains(m['category_id']));
        return Column(children: [
          OfflineBanner(repo: widget.repo, tenantId: widget.tenantId, queue: queue, onSent: () { widget.onCreated(); _reload(); }),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(children: [Expanded(child: TextField(
              controller: search,
              onChanged: (v) => setState(() => query = v),
              decoration: InputDecoration(
                hintText: 'ابحث عن منتج',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: query.isEmpty ? null : IconButton(icon: const Icon(Icons.close), tooltip: 'مسح البحث', onPressed: () => setState(() { search.clear(); query = ''; })),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Ds.primary, width: 2)),
              ),
            )),
            if (Features.of(context).on('hold_cart'))
              IconButton(
                tooltip: 'السلات المعلّقة',
                icon: const Icon(Icons.pause_circle_outline),
                onPressed: () async {
                  final lines = await pickHeldCart(context, widget.repo, widget.tenantId);
                  if (lines != null) setState(() { attemptKey = null; cart.restore(lines); });
                },
              ),
            ]),
          ),
          if (d.cats.isNotEmpty)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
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
                                padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
                                child: Row(children: [
                                  Text(sec.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: Ds.ink)),
                                  const SizedBox(width: 8),
                                  Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1), decoration: BoxDecoration(color: Ds.alt, borderRadius: BorderRadius.circular(10)), child: Text('${sec.items.length}', style: const TextStyle(color: Ds.muted, fontSize: 12, fontWeight: FontWeight.w600))),
                                ]),
                              ),
                            ),
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                            sliver: SliverGrid(
                              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 190, mainAxisExtent: 158, crossAxisSpacing: 12, mainAxisSpacing: 12),
                              delegate: SliverChildBuilderDelegate(
                                (_, i) {
                                  final m = sec.items[i];
                                  final id = m['id'] as String;
                                  final vs = d.variantsOf(id);
                                  final minP = vs.isEmpty ? null : vs.map((v) => v['price'] as num).reduce((a, b) => a < b ? a : b);
                                  return Reveal(index: i, child: _MenuTile(
                                    name: '${m['name']}', price: minP ?? m['price'] as num, fromPrice: minP != null, qty: cart.qtyOfItem(id),
                                    lowStock: hasShortage(id, d.recipes, d.materials),
                                    onAdd: d.modifiers.isNotEmpty ? () => _pickOptions(m, vs, d.modifiers) : vs.isEmpty ? () => _add(id) : () => _pickVariant(m, vs),
                                    onRemove: () { final k = cart.lastKeyOfItem(id); if (k != null) _remove(k); },
                                    onTapAt: vs.isEmpty && d.modifiers.isEmpty ? (p) => lastTap = p : null,
                                  ));
                                },
                                childCount: sec.items.length,
                              ),
                            ),
                          ),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 16)),
                      ],
                    ),
            ),
          ),
          _CartBar(key: cartKey, cart: cart, price: price, busy: busy, onOpen: () => _openCart(d)),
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
        child: ChoiceChip(
          label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 200), child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
          selected: selected, showCheckmark: false, onSelected: (_) => onTap(),
          backgroundColor: Ds.card, selectedColor: Ds.ink, elevation: selected ? 2 : 0, shadowColor: Ds.ink,
          side: BorderSide(color: selected ? Ds.ink : Ds.line), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          labelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: selected ? Colors.white : Ds.ink),
        ),
      );
}

String _initial(String name) {
  final t = name.trim();
  return t.isEmpty ? '؟' : String.fromCharCode(t.runes.first);
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({this.fromPrice = false, required this.name, required this.price, required this.qty, required this.lowStock, required this.onAdd, required this.onRemove, this.onTapAt});
  final String name;
  final num price;
  final int qty;
  final bool lowStock;
  final bool fromPrice;
  final VoidCallback onAdd, onRemove;
  final void Function(Offset)? onTapAt;
  @override
  Widget build(BuildContext context) {
    final sel = qty > 0;
    final (hb, hf) = Ds.hue(name);
    return Pressable(
      onTap: onAdd,
      onTapAt: onTapAt,
      scale: .95,
      child: AnimatedContainer(
        duration: Ds.med, curve: Ds.ease,
        decoration: BoxDecoration(
          color: Ds.card,
          borderRadius: BorderRadius.circular(Ds.rTile),
          border: Border.all(color: sel ? Ds.primary : Colors.transparent, width: 2),
          boxShadow: sel ? Ds.e2 : Ds.e1,
        ),
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            height: 54,
            decoration: BoxDecoration(color: hb, borderRadius: BorderRadius.circular(Ds.rTile - 8)),
            child: Stack(children: [
              Positioned(left: -8, bottom: -22, child: Icon(Icons.circle, size: 70, color: hf.withValues(alpha: .07))),
              Center(child: Text(_initial(name), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: hf, height: 1.2))),
              if (lowStock) PositionedDirectional(end: 6, top: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(color: Ds.warnSoft, borderRadius: BorderRadius.circular(8)), child: const Text('مخزون ناقص', style: TextStyle(color: Ds.warn, fontSize: 10.5, fontWeight: FontWeight.w700)))),
              if (sel)
                PositionedDirectional(
                  start: 6, top: 6,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(qty),
                    tween: Tween(begin: reduceMotion(context) ? 1 : .55, end: 1), duration: const Duration(milliseconds: 420), curve: Curves.elasticOut,
                    builder: (_, v, c) => Transform.scale(scale: v, child: c),
                    child: Container(constraints: const BoxConstraints(minWidth: 24), height: 24, padding: const EdgeInsets.symmetric(horizontal: 7), alignment: Alignment.center, decoration: BoxDecoration(color: Ds.primary, borderRadius: BorderRadius.circular(12)), child: Text('$qty', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13, height: 1.2))),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: SizedBox(height: 36, child: Align(alignment: AlignmentDirectional.topStart, child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, height: 1.3)))),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: FittedBox(fit: BoxFit.scaleDown, child: Text('${fromPrice ? 'من ' : ''}${money(price)} ج', style: const TextStyle(color: Ds.ink, fontWeight: FontWeight.w700, fontSize: 16))))),
              if (!sel)
                Container(width: 32, height: 32, decoration: BoxDecoration(color: Ds.primarySoft, borderRadius: BorderRadius.circular(11)), child: const Icon(Icons.add_rounded, size: 21, color: Ds.primary))
              else
                GestureDetector(onTap: onRemove, behavior: HitTestBehavior.opaque, child: Container(width: 32, height: 32, decoration: BoxDecoration(color: Ds.alt, borderRadius: BorderRadius.circular(11)), child: const Icon(Icons.remove_rounded, size: 21, color: Ds.ink))),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _CartBar extends StatelessWidget {
  const _CartBar({super.key, required this.cart, required this.price, required this.busy, required this.onOpen});
  final Cart cart;
  final Map<String, num> price;
  final bool busy;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: AnimatedSwitcher(
          duration: Ds.med, switchInCurve: Ds.ease, switchOutCurve: Curves.easeIn,
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .25), end: Offset.zero).animate(a), child: c)),
          child: cart.isEmpty
              ? Container(
                  key: const ValueKey('empty'),
                  height: 56, alignment: Alignment.center,
                  decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: Ds.line)),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.touch_app_outlined, size: 19, color: Ds.muted), SizedBox(width: 8), Flexible(child: Text('اضغط على المنتج لإضافته للطلب', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Ds.muted, fontWeight: FontWeight.w500)))]),
                )
              : Container(
                  key: const ValueKey('full'),
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
                  decoration: BoxDecoration(color: Ds.ink, borderRadius: BorderRadius.circular(24), boxShadow: Ds.e2),
                  child: Row(children: [
                    TweenAnimationBuilder<double>(
                      key: ValueKey(cart.itemCount),
                      tween: Tween(begin: reduceMotion(context) ? 1 : .7, end: 1), duration: const Duration(milliseconds: 420), curve: Curves.elasticOut,
                      builder: (_, v, c) => Transform.scale(scale: v, child: c),
                      child: Container(width: 40, height: 40, decoration: BoxDecoration(color: Ds.primary, borderRadius: BorderRadius.circular(14)), child: const Icon(Icons.shopping_bag_outlined, color: Colors.white, size: 21)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text('${cart.itemCount} صنف', style: const TextStyle(color: Color(0xFFB5B9D6), fontSize: 12, height: 1.2)),
                        FittedBox(fit: BoxFit.scaleDown, child: AnimatedMoney(cart.total(price), fmt: (v) => '${money(v)} ج', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 21, color: Colors.white, height: 1.25))),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Pressable(
                      onTap: busy ? null : onOpen,
                      child: Container(
                        height: 46, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17)),
                        child: const Text('مراجعة الطلب', style: TextStyle(color: Ds.ink, fontWeight: FontWeight.w700, fontSize: 14)),
                      ),
                    ),
                  ]),
                ),
        ),
      );
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.qty, required this.onAdd, required this.onRemove});
  final int qty;
  final VoidCallback onAdd, onRemove;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Ds.bg, borderRadius: BorderRadius.circular(14)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(onPressed: onRemove, icon: const Icon(Icons.remove_rounded, size: 20), tooltip: 'تقليل', visualDensity: VisualDensity.compact),
          AnimatedSwitcher(duration: Ds.fast, transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c), child: SizedBox(key: ValueKey(qty), width: 22, child: Text('$qty', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)))),
          IconButton(onPressed: onAdd, icon: const Icon(Icons.add_rounded, size: 20, color: Ds.primary), tooltip: 'زيادة', visualDensity: VisualDensity.compact),
        ]),
      );
}

class _CartSheet extends StatelessWidget {
  const _CartSheet({this.onHold, required this.cart, required this.menu, required this.table, required this.note, required this.busy, required this.onAdd, required this.onRemove, required this.onClear, required this.onSubmit});
  final Cart cart;
  final Map<String, Rec> menu;
  final TextEditingController table, note;
  final bool busy;
  final void Function(String) onAdd, onRemove;
  final VoidCallback onClear, onSubmit;
  final VoidCallback? onHold;
  @override
  Widget build(BuildContext context) {
    final ids = menu.keys.where((id) => cart.qtyOf(id) > 0).toList();
    final price = {for (final e in menu.entries) e.key: e.value['price'] as num};
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .88),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Expanded(child: Text('الطلب الحالي', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20))),
                if (onHold != null) IconButton(onPressed: onHold, icon: const Icon(Icons.pause_circle_outline), tooltip: 'علّق السلة'),
                TextButton.icon(onPressed: onClear, icon: const Icon(Icons.delete_outline, size: 19), label: const Text('مسح الطلب'), style: TextButton.styleFrom(foregroundColor: Ds.danger)),
              ]),
              const SizedBox(height: 4),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final id in ids)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Ds.bg, borderRadius: BorderRadius.circular(18)),
                      child: Row(children: [
                        Builder(builder: (_) {
                          final n = '${menu[id]!['name']}';
                          final (hb, hf) = Ds.hue(n);
                          return Container(width: 42, height: 42, alignment: Alignment.center, decoration: BoxDecoration(color: hb, borderRadius: BorderRadius.circular(14)), child: Text(_initial(n), style: TextStyle(color: hf, fontWeight: FontWeight.w700, fontSize: 19, height: 1.2)));
                        }),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${menu[id]!['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${money(price[id]!)} ج  ×  ${cart.qtyOf(id)}  =  ${money(price[id]! * cart.qtyOf(id))} ج', style: const TextStyle(color: Ds.muted, fontSize: 12.5)),
                        ])),
                        _Stepper(qty: cart.qtyOf(id), onAdd: () => onAdd(id), onRemove: () => onRemove(id)),
                      ]),
                    ),
                ]),
              ),
              const SizedBox(height: 6),
              Row(children: [
                SizedBox(width: 112, child: TextField(controller: table, maxLength: 40, decoration: const InputDecoration(labelText: 'طاولة', isDense: true, counterText: '', prefixIcon: Icon(Icons.table_restaurant_outlined, size: 19)))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: note, maxLength: 200, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)', isDense: true, counterText: ''))),
              ]),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(color: Ds.primarySoft, borderRadius: BorderRadius.circular(18)),
                child: Row(children: [
                  const Text('الإجمالي', style: TextStyle(color: Ds.primaryDark, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('${money(cart.total(price))} ج', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 26, color: Ds.primaryDark)))),
                ]),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: cart.isEmpty || busy ? null : onSubmit,
                icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check_rounded),
                label: const Text('تسجيل الطلب'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: Ds.ink),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _GridSkel extends StatelessWidget {
  const _GridSkel();
  @override
  Widget build(BuildContext context) => GridView.count(
        physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, padding: const EdgeInsets.all(16), crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: .88,
        children: [for (var i = 0; i < 6; i++) Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rTile), boxShadow: Ds.e1), child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skel(h: 62, r: 14), SizedBox(height: 12), Skel(h: 13), SizedBox(height: 6), Skel(w: 70, h: 13)]))],
      );
}
