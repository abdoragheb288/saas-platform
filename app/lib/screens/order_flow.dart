import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../logic/receipt.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../logic/payment.dart';
import '../logic/costing.dart';
import 'catalog_admin.dart';
import 'new_order.dart';
import 'sales_admin.dart';
import 'customers.dart';
import 'offers.dart';
import '../features.dart';
import 'credit.dart';
import 'common.dart';
import 'restaurant_pack.dart';
import 'pin.dart';
import 'receipt_sheet.dart';
import '../theme.dart';

/// Daily flow for a restaurant or cafe: take the order, prepare it, collect payment, read the day.
/// The server owns prices, numbering and status rules; this screen only drives it.
/// Fulfilment (new, preparing, ready, served) and payment are independent: an order can be paid
/// first (counter) or after it is served (table). Payment only RECORDS money collected outside the app.
class OrderFlow extends StatefulWidget {
  const OrderFlow({super.key, required this.repo, required this.tenantId, required this.canManageMenu, this.perms = const {'sell', 'discount', 'shifts', 'reports', 'customers', 'credit'}, required this.hasInventory, required this.hasRecipes, required this.account, this.businessType = 'restaurant'});
  final Repo repo;
  final String tenantId;
  final bool canManageMenu;
  /// What this user may do (server-enforced). Tabs the user cannot use are hidden.
  final Set<String> perms;
  /// Tenant has the inventory module: raw materials, recipes and stock.
  final bool hasInventory;
  /// Tenant also has the recipes module: recipe lines per product and automatic stock deduction.
  final bool hasRecipes;
  /// From tenant_settings: decides wording and whether the preparation step exists by default.
  final String businessType;
  final Widget account;
  @override
  State<OrderFlow> createState() => _OrderFlowState();
}

class _OrderFlowState extends State<OrderFlow> {
  int index = 0;
  // A section is built the first time it is opened, then kept alive (the order in progress survives tab switches).
  final visited = <int>{0};
  // Bumped each time the user returns to the order screen, so menu edits and price changes show up.
  int menuStamp = 0;
  Set<String> off = {};

  Future<void> _loadFeatures() async {
    final f = await widget.repo.features(widget.tenantId);
    if (mounted) setState(() { off = {for (final e in f.entries) if (!e.value) e.key}; menuStamp++; });
  }

  @override
  void initState() {
    super.initState();
    _loadFeatures();
    Features.changed.addListener(_loadFeatures);
  }

  @override
  void dispose() {
    Features.changed.removeListener(_loadFeatures);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repo, tenantId = widget.tenantId;
    final hasRecipes = widget.hasRecipes && !off.contains('recipes');
    final isFood = const {'restaurant', 'cafe', 'other'}.contains(widget.businessType);
    final prepOn = !off.contains('prep');
    return Features(off: off, child: Load<List<Rec>>(
      future: () => repo.openOrders(tenantId),
      live: () => repo.changes(['orders']),
      builder: (c, orders, reload) {
        final newCount = orders.where((o) => o['status'] == 'new').length;
        final unpaidCount = orders.where((o) => o['paid_at'] == null).length;
        final canSell = widget.perms.contains('sell');
        final pages = <(String, IconData, Widget Function())>[
          if (canSell) (isFood ? 'طلب جديد' : 'بيع جديد', Icons.add_shopping_cart, () => NewOrderTab(repo: repo, tenantId: tenantId, hasRecipes: hasRecipes, onCreated: reload, menuStamp: menuStamp)),
          if (canSell && prepOn) ('التحضير', Icons.soup_kitchen_outlined, () => PrepTab(repo: repo, orders: orders, onChanged: reload)),
          if (canSell) ('الكاشير', Icons.point_of_sale, () => CashierTab(repo: repo, tenantId: tenantId, orders: orders, onChanged: reload, canAdjust: widget.canManageMenu, prepOff: !prepOn)),
          if (widget.perms.contains('reports')) ('التقرير', Icons.bar_chart, () => ReportTab(repo: repo, tenantId: tenantId, refreshKey: orders.length)),
          if (widget.canManageMenu) (isFood ? 'القائمة' : 'المنتجات', isFood ? Icons.restaurant_menu : Icons.inventory_2_outlined, () => CatalogAdmin(repo: repo, tenantId: tenantId, hasInventory: widget.hasInventory, hasRecipes: hasRecipes, hasMaterials: widget.businessType != 'clothing')),
          ('حسابي', Icons.person_outline, () => widget.account),
        ];
        final badges = <int, int>{};
        for (var i = 0; i < pages.length; i++) {
          if (pages[i].$1 == 'التحضير') badges[i] = newCount;
          if (pages[i].$1 == 'الكاشير') badges[i] = unpaidCount;
        }
        return Column(children: [
          Expanded(
            child: TabFade(
              trigger: index,
              child: IndexedStack(index: index, children: [
                for (var i = 0; i < pages.length; i++) visited.contains(i) ? pages[i].$3() : const SizedBox.shrink(),
              ]),
            ),
          ),
          _NavBar(
            index: index,
            items: [for (final p in pages) (p.$1, p.$2)],
            badges: badges,
            badgeColor: (i) => (i < pages.length && pages[i].$1 == 'التحضير') ? Ds.accent : Ds.danger,
            onSelect: (i) => setState(() {
              if (i == 0 && index != 0) menuStamp++;
              index = i;
              visited.add(i);
            }),
          ),
        ]);
      },
    ));
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.index, required this.items, required this.badges, required this.badgeColor, required this.onSelect});
  final int index;
  final List<(String, IconData)> items;
  final Map<int, int> badges;
  final Color Function(int) badgeColor;
  final ValueChanged<int> onSelect;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Ds.card, boxShadow: [BoxShadow(color: Ds.ink.withValues(alpha: .08), blurRadius: 24, offset: const Offset(0, -6))], borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: Pressable(
                    onTap: () => onSelect(i),
                    scale: .92,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      AnimatedContainer(
                        duration: Ds.med, curve: Ds.ease,
                        width: i == index ? 54 : 34, height: 32,
                        decoration: BoxDecoration(color: i == index ? Ds.primarySoft : Colors.transparent, borderRadius: BorderRadius.circular(16)),
                        child: Center(child: _Badged(count: badges[i] ?? 0, color: badgeColor(i), child: Icon(items[i].$2, size: 23, color: i == index ? Ds.primary : Ds.muted))),
                      ),
                      const SizedBox(height: 3),
                      Text(items[i].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: i == index ? FontWeight.w700 : FontWeight.w500, color: i == index ? Ds.primary : Ds.muted)),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      );
}

class _Badged extends StatelessWidget {
  const _Badged({required this.count, required this.color, required this.child});
  final int count;
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) => Badge(isLabelVisible: count > 0, label: TweenAnimationBuilder<double>(key: ValueKey(count), tween: Tween(begin: reduceMotion(context) ? 1 : .4, end: 1), duration: const Duration(milliseconds: 450), curve: Curves.elasticOut, builder: (_, v, c) => Transform.scale(scale: v, child: c), child: Text('$count')), backgroundColor: color, child: child);
}

// ---------------------------------------------------------------- shared order card

String _ago(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return '';
  final m = DateTime.now().difference(d.toLocal()).inMinutes;
  return m < 1 ? 'دلوقتي' : m < 60 ? 'من $m د' : 'من ${m ~/ 60} س';
}

const _statusLabel = {'new': 'جديد', 'preparing': 'بيتحضّر', 'ready': 'جاهز', 'served': 'اتسلّم'};

Widget _chip(String text, Color color) => AnimatedContainer(
      duration: Ds.fast,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: .11), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );

Color _statusTone(String? s) => switch (s) { 'new' => Ds.info, 'preparing' => Ds.warn, 'ready' => Ds.success, _ => Ds.muted };

Widget _payChip(Rec o) => o['paid_at'] == null
    ? _chip('لم يُحصَّل', Ds.danger)
    : _chip(o['payment_method'] == 'card' ? 'اتحصّل بالبطاقة' : o['payment_method'] == 'credit' ? 'اتحصّل بالرصيد' : 'اتحصّل نقدًا', Ds.success);

Widget _orderHeader(Rec o, {Widget? trailing}) => Row(children: [
      Container(constraints: const BoxConstraints(minWidth: 46), height: 46, padding: const EdgeInsets.symmetric(horizontal: 8), alignment: Alignment.center, decoration: BoxDecoration(color: _statusTone(o['status'] as String?).withValues(alpha: .12), borderRadius: BorderRadius.circular(15)), child: Text('#${o['number']}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: _statusTone(o['status'] as String?)))),
      const SizedBox(width: 10),
      Expanded(child: Text(((o['table_label'] ?? '') as String).isEmpty ? 'بدون طاولة' : '${o['table_label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17))),
      const Icon(Icons.schedule, size: 14, color: Ds.muted), const SizedBox(width: 4),
      Text(_ago(o['created_at'] as String?), style: const TextStyle(color: Ds.muted, fontSize: 12.5)),
      ?trailing,
    ]);

Widget _orderLines(Rec o) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final i in (o['order_items'] as List)) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('${i['qty']} × ${i['name']}', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500))),
        if (((o['note'] ?? '') as String).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('ملاحظة: ${o['note']}', style: const TextStyle(color: Ds.warn))),
      ]),
    );

Future<void> _cancelOrder(BuildContext c, Repo repo, Rec o, VoidCallback done) async {
  final ok = await showDialog<bool>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text('إلغاء الطلب رقم ${o['number']}؟'),
      content: Text(o['status'] == 'new' ? 'الطلب الملغي مبيدخلش في التقرير ومينفعش يرجع. المخزون مش هيتأثر.' : 'الطلب الملغي مبيدخلش في التقرير ومينفعش يرجع. التحضير بدأ، فالمواد الخام اللي اتخصمت مش هترجع للمخزون.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إلغاء الطلب'))],
    ),
  );
  if (ok == true && c.mounted) await guarded(c, () => repo.setOrderStatus(o['id'] as String, 'cancelled'), done);
}

// ---------------------------------------------------------------- preparation

class PrepTab extends StatelessWidget {
  const PrepTab({super.key, required this.repo, required this.orders, required this.onChanged});
  final Repo repo;
  final List<Rec> orders;
  final VoidCallback onChanged;

  // next step and button label per status
  static const _next = {'new': ('preparing', 'بدء التحضير'), 'preparing': ('ready', 'الطلب جاهز'), 'ready': ('served', 'تم التسليم')};

  @override
  Widget build(BuildContext context) {
    final list = orders.where((o) => _next.containsKey(o['status'])).toList();
    if (list.isEmpty) return const Empty('مفيش طلبات محتاجة تحضير أو تسليم دلوقتي');
    int n(String st) => list.where((o) => o['status'] == st).length;
    Widget stat(String label, int v, Color c) => Expanded(child: Container(
          margin: const EdgeInsetsDirectional.only(end: 8), padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
          child: Column(children: [AnimatedSwitcher(duration: Ds.med, transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w), child: Text('$v', key: ValueKey(v), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: c, height: 1.2))), Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c))]),
        ));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: [
      Row(children: [stat('جديد', n('new'), Ds.info), stat('بيتحضّر', n('preparing'), Ds.warn), stat('جاهز', n('ready'), Ds.success)]),
      const SizedBox(height: 14),
      for (final o in list)
        Reveal(index: list.indexOf(o), child: AnimatedContainer(
          key: ValueKey('${o['id']}'),
          duration: Ds.med,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AnimatedContainer(duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic, height: 4, color: _statusTone(o['status'] as String?)),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _orderHeader(o, trailing: o['paid_at'] != null ? null : IconButton(onPressed: () => _cancelOrder(context, repo, o, onChanged), icon: const Icon(Icons.close, size: 20), tooltip: 'إلغاء الطلب', visualDensity: VisualDensity.compact)),
                const SizedBox(height: 8),
                AnimatedSwitcher(duration: const Duration(milliseconds: 320), switchInCurve: Curves.easeOutCubic, transitionBuilder: (w, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(.2, 0), end: Offset.zero).animate(a), child: w)), child: Row(key: ValueKey('${o['status']}-${o['paid_at'] != null}'), children: [_chip(_statusLabel[o['status']] ?? '', _statusTone(o['status'] as String?)), const SizedBox(width: 6), _payChip(o), const Spacer(), if (Features.of(context).on('tables')) IconButton(tooltip: 'نسخ تذكرة المطبخ', visualDensity: VisualDensity.compact, onPressed: () async { await Clipboard.setData(ClipboardData(text: kitchenTicketText(o))); if (context.mounted) toast(context, 'اتنسخت تذكرة المطبخ'); }, icon: const Icon(Icons.restaurant_menu_outlined, size: 20))])),
                const Divider(height: 22),
                _orderLines(o),
                CoursePanel(repo: repo, order: o, onChanged: onChanged),
                const SizedBox(height: 4),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: o['status'] == 'new' ? Ds.ink : (o['status'] == 'preparing' ? Ds.success : Ds.primary)),
                  onPressed: () => guarded(context, () => repo.setOrderStatus(o['id'] as String, _next[o['status']]!.$1), onChanged),
                  child: AnimatedSwitcher(duration: Ds.med, transitionBuilder: (w, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .92, end: 1.0).animate(a), child: w)), child: Text(_next[o['status']]!.$2, key: ValueKey(o['status']))),
                ),
              ]),
            ),
          ]),
        )),
    ]);
  }
}

// ---------------------------------------------------------------- cashier

/// Records money collected OUTSIDE the app (cash drawer, card terminal). Nothing is charged from here.
num _tipOf(num due, int pct) => (due * pct).round() / 100;

class CashierTab extends StatelessWidget {
  const CashierTab({super.key, required this.repo, required this.tenantId, required this.orders, required this.onChanged, this.canAdjust = false, this.prepOff = false});
  final Repo repo;
  final String tenantId;
  final List<Rec> orders;
  final VoidCallback onChanged;
  final bool canAdjust;
  /// No preparation step (retail): a sale is served the moment it is paid, so stock is deducted at the sale.
  final bool prepOff;

  Future<void> _link(BuildContext c, Rec o) async {
    final x = await pickCustomer(c, repo, tenantId);
    if (x == null || !c.mounted) return;
    await guarded(c, () => repo.setOrderCustomer(o['id'] as String, x['id'] as String), () { if (c.mounted) toast(c, 'تم ربط الطلب بالعميل ${x['name']}'); });
  }

  Future<void> _record(BuildContext c, Rec o, String method) async {
    final total = o['total'] as num;
    final base = (o['due'] as num?) ?? total;
    var pct = 0;
    var reason = 'عميل دائم';
    var split = false;
    var tipPct = 0;
    final tipsOn = Features.of(c).on('tips');
    final cashCtl = TextEditingController();
    final res = await showModalBottomSheet<bool>(
      context: c,
      isScrollControlled: true,
      sheetAnimationStyle: const AnimationStyle(duration: Duration(milliseconds: 340), reverseDuration: Duration(milliseconds: 220), curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final disc = discountFor(total, pct);
        final due = pct == 0 ? base : amountDue(total, disc);
        final sp = split ? splitOf(due, num.tryParse(cashCtl.text.trim())) : null;
        final canConfirm = !split || sp != null;
        Widget chip(String label, bool on, VoidCallback f) => ChoiceChip(label: Text(label), selected: on, labelStyle: TextStyle(fontWeight: FontWeight.w600, color: on ? Colors.white : Ds.ink), onSelected: (_) => f());
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(22, 0, 22, 18 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('تسجيل تحصيل ${money(due)} ج ${split ? 'مقسّمة' : method == 'cash' ? 'نقدًا' : 'بالبطاقة'}؟', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.5)),
              Text('الطلب رقم ${o['number']}', textAlign: TextAlign.center, style: const TextStyle(color: Ds.muted)),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(color: Ds.bg, borderRadius: BorderRadius.circular(16)),
                child: Row(children: [
                  const Text('المطلوب', style: TextStyle(color: Ds.muted, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 8),
                  Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: FittedBox(fit: BoxFit.scaleDown, child: Text('${money(due)} ج', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Ds.ink))))),
                ]),
              ),
              const SizedBox(height: 12),
              const Text('خصم', style: TextStyle(color: Ds.muted, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [for (final p in const [0, 5, 10, 15]) chip(p == 0 ? 'بدون' : '$p%', pct == p, () => set(() => pct = p))]),
              if (pct > 0) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [for (final r in const ['عميل دائم', 'عرض', 'تعويض', 'موظف']) chip(r, reason == r, () => set(() => reason = r))]),
                Padding(padding: const EdgeInsets.only(top: 6), child: Text('خصم ${money(disc)} ج. الكاشير له حد أقصى بيحدده المالك.', style: const TextStyle(color: Ds.muted, fontSize: 12.5))),
              ],
              const SizedBox(height: 4),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('تقسيم الدفع (نقدي + بطاقة)', style: TextStyle(fontWeight: FontWeight.w600)), value: split, onChanged: (v) => set(() => split = v)),
              if (split) ...[
                TextField(controller: cashCtl, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => set(() {}), decoration: const InputDecoration(labelText: 'المبلغ النقدي')),
                Padding(padding: const EdgeInsets.only(top: 8), child: Text(sp == null ? 'اكتب مبلغ نقدي أقل من المطلوب. الباقي بالبطاقة.' : 'نقدًا ${money(sp.cash)} ج + بطاقة ${money(sp.card)} ج', style: TextStyle(color: sp == null ? Ds.muted : Ds.ink, fontWeight: FontWeight.w600))),
              ] else
                Text(method == 'cash' ? 'سجّل ده بعد ما تستلم الفلوس فعلًا.' : 'سجّل ده بعد ما ماكينة البطاقة تأكد العملية. التطبيق مبيسحبش من أي بطاقة.', style: const TextStyle(color: Ds.muted, height: 1.6)),
              if (tipsOn) ...[
                const SizedBox(height: 10),
                const Text('بقشيش (منفصل عن الإيراد)', style: TextStyle(color: Ds.muted, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [for (final p in const [0, 5, 10, 15]) chip(p == 0 ? 'بدون' : '$p%', tipPct == p, () => set(() => tipPct = p))]),
                if (tipPct > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Text('بقشيش ${money(_tipOf(due, tipPct))} ج بيتسجل لوحده، مش جزء من المطلوب.', style: const TextStyle(color: Ds.muted, fontSize: 12.5))),
              ],
              const SizedBox(height: 16),
              FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: Ds.success), onPressed: canConfirm ? () => Navigator.pop(ctx, true) : null, child: const Text('تم الاستلام')),
              const SizedBox(height: 6),
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            ]),
          ),
        );
      }),
    );
    if (res == true && c.mounted) {
      final sp = split ? splitOf(pct == 0 ? base : amountDue(total, discountFor(total, pct)), num.tryParse(cashCtl.text.trim())) : null;
      await guarded(c, () async {
        // Retail: no preparation step, so the sale is served (and stock deducted) before the money is recorded.
        // If the serve fails (short stock), nothing is recorded and the order stays open in the cashier.
        if (prepOff) await repo.setOrderStatus(o['id'] as String, 'served');
        if (pct > 0) {
          try {
            await repo.applyDiscount(o['id'] as String, 'percent', pct, reason);
          } catch (e) {
            if (e is String && e.contains('اطلب من المدير') && c.mounted && Features.of(c).on('pin')) {
              final ap = await askApproval(c, repo, tenantId, o['id'] as String, 'discount');
              if (ap == null) throw 'اتلغى الخصم';
              await repo.applyDiscountApproved(o['id'] as String, 'percent', pct, reason, ap);
            } else {
              rethrow;
            }
          }
        }
        if (sp != null) {
          await repo.paySplit(o['id'] as String, [{'method': 'cash', 'amount': sp.cash}, {'method': 'card', 'amount': sp.card}]);
        } else {
          await repo.payOrder(o['id'] as String, method);
        }
        if (tipsOn && tipPct > 0) await repo.recordTip(o['id'] as String, method, _tipOf(pct == 0 ? base : amountDue(total, discountFor(total, pct)), tipPct));
      }, () { onChanged(); if (c.mounted) showSuccessCheck(c, label: 'تم التحصيل'); });
    }
  }

  /// One card per table that has two or more unpaid orders: pay the whole table at once.
  List<Widget> _tabCards(BuildContext c, List<Rec> unpaid) {
    final byTable = <String, List<Rec>>{};
    for (final o in unpaid) {
      final t = ((o['table_label'] ?? '') as String).trim();
      if (t.isNotEmpty && o['status'] != 'cancelled') byTable.putIfAbsent(t, () => []).add(o);
    }
    return [
      for (final e in byTable.entries)
        if (e.value.length >= 2)
          Container(
            margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), border: Border.all(color: Ds.primary.withValues(alpha: .35)), boxShadow: Ds.e1),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.table_restaurant_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text('حساب طاولة ${e.key}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                Text('${e.value.length} طلبات', style: const TextStyle(color: Ds.muted, fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                const Text('إجمالي الطاولة', style: TextStyle(color: Ds.muted, fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: FittedBox(fit: BoxFit.scaleDown, child: Text('${money(e.value.fold<num>(0, (a, o) => a + ((o['due'] ?? o['total']) as num)))} ج', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700))))),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: Ds.ink), onPressed: () => _payTable(c, e.key, e.value, 'cash'), child: const Text('دفع الطاولة نقدًا'))),
                const SizedBox(width: 10),
                Expanded(child: OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: () => _payTable(c, e.key, e.value, 'card'), child: const Text('بالبطاقة'))),
              ]),
            ]),
          ),
    ];
  }

  Future<void> _payTable(BuildContext c, String table, List<Rec> list, String method) async {
    final sum = list.fold<num>(0, (a, o) => a + ((o['due'] ?? o['total']) as num));
    final ok = await showModalBottomSheet<bool>(
      context: c,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('تسجيل تحصيل ${money(sum)} ج لطاولة $table ${method == 'cash' ? 'نقدًا' : 'بالبطاقة'}؟', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.5)),
            Text('${list.length} طلبات هتتسجّل مرة واحدة. سجّل ده بعد ما تستلم الفلوس فعلًا.', textAlign: TextAlign.center, style: const TextStyle(color: Ds.muted, height: 1.6)),
            const SizedBox(height: 16),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: Ds.success), onPressed: () => Navigator.pop(ctx, true), child: const Text('تم استلام حساب الطاولة')),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          ]),
        ),
      ),
    );
    if (ok == true && c.mounted) {
      await guarded(c, () => repo.payTable(tenantId, table, method), () { onChanged(); if (c.mounted) showSuccessCheck(c, label: 'تم التحصيل'); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final unpaid = orders.where((o) => o['paid_at'] == null).toList();
    final sum = unpaid.fold<num>(0, (a, o) => a + ((o['due'] ?? o['total']) as num));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: [
      _ShiftBar(repo: repo, tenantId: tenantId),
      const Notice('الكاشير بيسجّل التحصيل بس. الفلوس بتتحصّل نقدًا أو على ماكينة البطاقة برّه التطبيق.'),
      if (unpaid.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Row(children: [const Text('مستني تحصيل', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)), const SizedBox(width: 8), Expanded(child: Text('${unpaid.length} طلب • ${money(sum)} ج', textAlign: TextAlign.end, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.muted, fontWeight: FontWeight.w600))), IconButton(tooltip: 'العروض وقوائم الأسعار', visualDensity: VisualDensity.compact, onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => OffersPage(repo: repo, tenantId: tenantId, canEdit: canAdjust))), icon: const Icon(Icons.local_offer_outlined)), if (Features.of(context).on('customers')) IconButton(tooltip: 'العملاء', visualDensity: VisualDensity.compact, onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CustomersPage(repo: repo, tenantId: tenantId, canAdjustPoints: canAdjust))), icon: const Icon(Icons.people_outline))])),
      if (unpaid.isEmpty) Align(alignment: AlignmentDirectional.centerEnd, child: Row(mainAxisSize: MainAxisSize.min, children: [if (Features.of(context).on('promotions') || Features.of(context).on('price_lists')) IconButton(tooltip: 'العروض وقوائم الأسعار', visualDensity: VisualDensity.compact, onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => OffersPage(repo: repo, tenantId: tenantId, canEdit: canAdjust))), icon: const Icon(Icons.local_offer_outlined)), IconButton(tooltip: 'العملاء', visualDensity: VisualDensity.compact, onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CustomersPage(repo: repo, tenantId: tenantId, canAdjustPoints: canAdjust))), icon: const Icon(Icons.people_outline))])),
      if (unpaid.isEmpty) const Padding(padding: EdgeInsets.only(top: 40), child: Empty('مفيش طلبات مستنية تحصيل', icon: Icons.receipt_long_outlined)),
      if (Features.of(context).on('tables')) ..._tabCards(context, unpaid),
      for (final o in unpaid)
        Reveal(index: unpaid.indexOf(o), child: Container(
          margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _orderHeader(o),
            const SizedBox(height: 8),
            Row(children: [_chip(_statusLabel[o['status']] ?? '', _statusTone(o['status'] as String?)), const Spacer(), IconButton(tooltip: 'الإيصال', visualDensity: VisualDensity.compact, onPressed: () => showReceiptSheet(context, receiptText(o)), icon: const Icon(Icons.receipt_long_outlined)), IconButton(tooltip: 'عرض', visualDensity: VisualDensity.compact, onPressed: () async { if (await pickPromotion(context, repo, tenantId, o)) onChanged(); }, icon: const Icon(Icons.local_offer_outlined, size: 20)), IconButton(tooltip: 'قائمة أسعار', visualDensity: VisualDensity.compact, onPressed: () async { if (await pickPriceList(context, repo, tenantId, o)) onChanged(); }, icon: const Icon(Icons.price_change_outlined, size: 20)), IconButton(tooltip: 'ربط عميل', visualDensity: VisualDensity.compact, onPressed: () => _link(context, o), icon: const Icon(Icons.person_add_alt_1_outlined, size: 20))]),
            const Divider(height: 22),
            _orderLines(o),
            Container(
              margin: const EdgeInsets.symmetric(vertical: 8), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: Ds.bg, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [const Text('المطلوب', style: TextStyle(color: Ds.muted, fontWeight: FontWeight.w600)), const SizedBox(width: 8), Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: FittedBox(fit: BoxFit.scaleDown, child: Text('${money(((o['due'] ?? o['total']) as num))} ج', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: Ds.ink)))))]),
            ),
            Row(children: [
              Expanded(child: FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: Ds.ink), onPressed: () => _record(context, o, 'cash'), icon: const Icon(Icons.payments_outlined), label: const Text('نقدًا'))),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)), onPressed: () => _record(context, o, 'card'), icon: const Icon(Icons.credit_card), label: const Text('بطاقة'))),
            ]),
            if (Features.of(context).on('credit')) TextButton.icon(onPressed: () async {
              if (prepOff) {
                var served = false;
                await guarded(context, () async { await repo.setOrderStatus(o['id'] as String, 'served'); served = true; });
                if (!served || !context.mounted) return;
              }
              if (await payWithCredit(context, repo, tenantId, o) && context.mounted) { onChanged(); showSuccessCheck(context, label: 'تم التحصيل'); }
            }, icon: const Icon(Icons.account_balance_wallet_outlined, size: 18), label: const Text('الدفع بالرصيد')),
          ]),
        )),
    ]);
  }
}

// ---------------------------------------------------------------- daily report

class ReportTab extends StatefulWidget {
  const ReportTab({super.key, required this.repo, required this.tenantId, required this.refreshKey});
  final Repo repo;
  final String tenantId;
  /// Changes when orders change, so the day figures refresh without a manual reload.
  final int refreshKey;
  @override
  State<ReportTab> createState() => _ReportTabState();
}

class _ReportTabState extends State<ReportTab> {
  // null = today. "Today" and the day boundary (midnight, Cairo) are decided by the server, not this device.
  DateTime? day;
  DateTime? serverToday;
  late Future<Rec> f = _fetch();
  Rec? flow;

  Future<Rec> _fetch() async {
    final r = await widget.repo.dailyReport(widget.tenantId, day);
    try { flow = await widget.repo.reportV2(widget.tenantId, day); } catch (_) { flow = null; }
    final d = DateTime.parse(r['day'] as String);
    if (day == null) serverToday = d;
    return r;
  }

  void _load() => setState(() { f = _fetch(); });

  @override
  void didUpdateWidget(ReportTab old) {
    super.didUpdateWidget(old);
    if (old.refreshKey != widget.refreshKey) _load();
  }

  void _shift(int d) {
    final base = day ?? serverToday ?? DateTime.now();
    final next = DateTime(base.year, base.month, base.day + d);
    final t = serverToday;
    day = (t != null && !next.isBefore(DateTime(t.year, t.month, t.day))) ? null : next;
    _load();
  }

  Widget _profitCard(ProfitView v) {
    final mg = v.margin;
    Widget cell(String label, Widget value) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Ds.muted, fontSize: 12)),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: value),
        ]));
    return Reveal(index: 4, child: Container(
      margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('الربح من الطلبات المحسوبة', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
          if (mg != null) Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: mg < 0 ? Ds.dangerSoft : mg < 30 ? Ds.warnSoft : Ds.successSoft, borderRadius: BorderRadius.circular(20)),
            child: Text('هامش ${pctText(mg)}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: mg < 0 ? Ds.danger : mg < 30 ? Ds.warn : Ds.success)),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          cell('الربح', AnimatedMoney(v.profit, fmt: (x) => '${money(x)} ج', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: v.profit < 0 ? Ds.danger : Ds.ink))),
          cell('التكلفة', AnimatedMoney(v.cost, fmt: (x) => '${money(x)} ج', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
          cell('إيراد محسوب', AnimatedMoney(v.revenue, fmt: (x) => '${money(x)} ج', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
        ]),
        if (v.uncosted > 0) Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(children: [
            const Icon(Icons.info_outline, size: 16, color: Ds.warn),
            const SizedBox(width: 6),
            Expanded(child: Text('${v.uncosted} طلب مش داخل في الربح عشان تكلفته ناقصة (منتج بدون وصفة أو مادة بدون سعر)', style: const TextStyle(color: Ds.warn, fontSize: 12))),
          ]),
        ),
      ]),
    ));
  }

  Widget _stat(String label, String value, {Color? color, String? sub, IconData? icon, bool hero = false, num? heroValue, int i = 0}) => Reveal(index: i, child: Container(
        margin: EdgeInsets.only(bottom: 12, left: 0, right: 0),
        decoration: BoxDecoration(
          gradient: hero ? const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF312E81), Color(0xFF12142B)]) : null,
          color: hero ? null : Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: hero ? Ds.e2 : Ds.e1,
        ),
        padding: EdgeInsets.all(hero ? 20 : 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (icon != null) Container(width: 28, height: 28, margin: const EdgeInsetsDirectional.only(end: 8), decoration: BoxDecoration(color: hero ? Colors.white12 : (color ?? Ds.primary).withValues(alpha: .1), borderRadius: BorderRadius.circular(9)), child: Icon(icon, size: 16, color: hero ? Colors.white : (color ?? Ds.primary))),
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: hero ? const Color(0xFFC3C6E6) : Ds.muted, fontWeight: FontWeight.w600, fontSize: 13))),
          ]),
          SizedBox(height: hero ? 10 : 6),
          FittedBox(fit: BoxFit.scaleDown, child: (hero && heroValue != null) ? AnimatedMoney(heroValue, fmt: (v) => '${money(v)} ج', style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w700, height: 1.2, color: Colors.white)) : Text(value, style: TextStyle(fontSize: hero ? 38 : 24, fontWeight: FontWeight.w700, height: 1.2, color: hero ? Colors.white : (color ?? Ds.ink)))),
          if (sub != null) Text(sub, style: TextStyle(color: hero ? Colors.white70 : Ds.muted, fontSize: 12.5)),
        ]),
      ));

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          // the row is right-to-left in Arabic: the right arrow goes back in time
          IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_right), tooltip: 'اليوم السابق'),
          Expanded(child: Center(child: Text(day == null ? 'اليوم' : '${day!.day}/${day!.month}/${day!.year}', style: Theme.of(context).textTheme.titleMedium))),
          IconButton(onPressed: day == null ? null : () => _shift(1), icon: const Icon(Icons.chevron_left), tooltip: 'اليوم التالي'),
        ]),
        FutureBuilder<Rec>(
          future: f,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done) return const Column(children: [Skel(h: 120, r: 20), SizedBox(height: 12), Skel(h: 80, r: 20), SizedBox(height: 12), Skel(h: 80, r: 20)]);
            if (s.hasError) return Column(children: [const Empty('تعذر تحميل التقرير'), TextButton(onPressed: _load, child: const Text('حاول تاني'))]);
            final r = s.data!;
            final paid = r['paid_count'] as int;
            final revenue = r['revenue'] as num;
            final top = (r['top_items'] as List).cast<Map>();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _stat('المحصّل', '${money(revenue)} ج', icon: Icons.account_balance_wallet_outlined, hero: true, heroValue: revenue),
              Row(children: [
                Expanded(child: _stat('طلبات مدفوعة', '$paid', icon: Icons.receipt_long_outlined, i: 1)),
                const SizedBox(width: 12),
                Expanded(child: _stat('متوسط الطلب', icon: Icons.trending_up, i: 2, paid == 0 ? '-' : '${money(revenue / paid)} ج')),
              ]),
              Reveal(index: 3, child: Container(
                margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('طرق التحصيل', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 12),
                  SplitBar(parts: [((r['cash'] as num).toDouble(), Ds.primary), ((r['card'] as num).toDouble(), Ds.accent)]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: Row(children: [Container(width: 10, height: 10, decoration: BoxDecoration(color: Ds.primary, borderRadius: BorderRadius.circular(3))), const SizedBox(width: 8), const Text('نقدًا', style: TextStyle(color: Ds.muted)), const SizedBox(width: 6), Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('${money(r['cash'] as num)} ج', style: const TextStyle(fontWeight: FontWeight.w700))))])),
                    Expanded(child: Row(children: [Container(width: 10, height: 10, decoration: BoxDecoration(color: Ds.accent, borderRadius: BorderRadius.circular(3))), const SizedBox(width: 8), const Text('بطاقة', style: TextStyle(color: Ds.muted)), const SizedBox(width: 6), Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('${money(r['card'] as num)} ج', style: const TextStyle(fontWeight: FontWeight.w700))))])),
                  ]),
                ]),
              )),
              if (flow != null) MoneyFlowCard(v: flow!),
              if (Features.of(context).on('credit')) CreditBlock(repo: widget.repo, tenantId: widget.tenantId),
              if (r.containsKey('costed_count')) Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(children: [
                  Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RefundPage(repo: widget.repo, tenantId: widget.tenantId))).then((_) => _load()), icon: const Icon(Icons.undo), label: const Text('مرتجع'))),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton.icon(onPressed: () => showSalesSettings(context, widget.repo, widget.tenantId), icon: const Icon(Icons.tune), label: const Text('إعدادات المبيعات'))),
                ]),
              ),
              if (profitOf(r) != null) _profitCard(profitOf(r)!),
              Row(children: [
                Expanded(child: _stat('طلبات ملغية', '${r['cancelled_count']}', icon: Icons.cancel_outlined, i: 4)),
                const SizedBox(width: 12),
                Expanded(child: _stat('لسه ما اتحصّلش', '${r['unpaid_count']}', icon: Icons.hourglass_empty, i: 5, color: Ds.warn, sub: '${money(r['unpaid_total'] as num)} ج')),
              ]),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('الأكثر مبيعًا', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  if (top.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('لا توجد مبيعات في اليوم ده', style: TextStyle(color: Ds.muted))),
                  for (var i = 0; i < top.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [Expanded(child: Text('${top[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500))), Text('${top[i]['qty']}', style: const TextStyle(fontWeight: FontWeight.w700))]),
                        const SizedBox(height: 6),
                        ClipRRect(borderRadius: BorderRadius.circular(6), child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1), duration: Duration(milliseconds: 500 + i * 90), curve: Ds.ease,
                          builder: (_, v, _) => LinearProgressIndicator(value: ((top[i]['qty'] as num) / (top.map((e) => e['qty'] as num).reduce((a, b) => a > b ? a : b))).toDouble() * v, minHeight: 8, backgroundColor: Ds.alt, color: i == 0 ? Ds.primary : const Color(0xFF8B86E0)),
                        )),
                      ]),
                    ),
                ]),
              ),
              const Padding(padding: EdgeInsets.all(8), child: Text('المحصّل = التحصيلات المسجّلة في اليوم ده بتوقيت القاهرة (من منتصف الليل لمنتصف الليل). «لسه ما اتحصّلش» بيعدّ كل الطلبات المفتوحة النهاردة وقبل كده.', style: TextStyle(color: Ds.muted, fontSize: 12))),
            ]);
          },
        ),
      ]);
}


/// Cash drawer shift: open with the starting cash, close with the counted cash. Money still moves outside the app.
class _ShiftBar extends StatefulWidget {
  const _ShiftBar({required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  State<_ShiftBar> createState() => _ShiftBarState();
}

class _ShiftBarState extends State<_ShiftBar> {
  late Future<Rec?> f = widget.repo.currentShift(widget.tenantId);
  void _reload() => setState(() { f = widget.repo.currentShift(widget.tenantId); });

  Future<num?> _askAmount(String title, String label, String cta) async {
    final ctl = TextEditingController();
    final v = await showDialog<num>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctl, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: label)),
        actions: [
          FilledButton(onPressed: () { final n = num.tryParse(ctl.text.trim()); if (n != null && n >= 0) Navigator.pop(ctx, n); }, child: Text(cta)),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        ],
      ),
    );
    return v;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Rec?>(
        future: f,
        builder: (c, snap) {
          if (snap.connectionState != ConnectionState.done) return const SizedBox.shrink();
          final sh = snap.data;
          return Container(
            margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
            child: Row(children: [
              Container(width: 40, height: 40, decoration: BoxDecoration(color: sh == null ? Ds.bg : Ds.successSoft, borderRadius: BorderRadius.circular(14)), child: Icon(Icons.lock_clock, color: sh == null ? Ds.muted : Ds.success)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(sh == null ? 'مفيش وردية مفتوحة' : 'وردية مفتوحة', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(sh == null ? 'افتح وردية عشان تقارن النقدية في آخر اليوم' : 'رصيد البداية ${money(sh['opening_cash'] as num)} ج', style: const TextStyle(color: Ds.muted, fontSize: 12.5)),
              ])),
              const SizedBox(width: 8),
              sh == null
                  ? FilledButton(onPressed: () async {
                      final n = await _askAmount('فتح وردية', 'النقدية في الدُرج', 'فتح');
                      if (n != null && context.mounted) await guarded(context, () => widget.repo.openShift(widget.tenantId, n), _reload);
                    }, child: const Text('فتح'))
                  : OutlinedButton(onPressed: () async {
                      final n = await _askAmount('قفل الوردية', 'النقدية اللي عديتها', 'قفل');
                      if (n == null || !context.mounted) return;
                      try {
                        final r = await widget.repo.closeShift(sh['id'] as String, n, null);
                        _reload();
                        if (context.mounted) {
                          final d = r['difference'] as num;
                          toast(context, d == 0 ? 'تم قفل الوردية. النقدية مظبوطة' : 'تم قفل الوردية. ${d < 0 ? 'عجز' : 'زيادة'} ${money(d.abs())} ج');
                        }
                      } catch (e) {
                        if (context.mounted) toast(context, e is String ? e : 'تعذر تنفيذ العملية');
                      }
                    }, child: const Text('قفل')),
            ]),
          );
        },
      );
}
