import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import 'common.dart';

/// Daily flow for a restaurant or cafe: take the order, prepare it, collect payment, read the day.
/// The server owns prices, numbering and status rules; this screen only drives it.
/// Fulfilment (new, preparing, ready, served) and payment are independent: an order can be paid
/// first (counter) or after it is served (table). Payment only RECORDS money collected outside the app.
class OrderFlow extends StatefulWidget {
  const OrderFlow({super.key, required this.repo, required this.tenantId, required this.canManageMenu, required this.account});
  final Repo repo;
  final String tenantId;
  final bool canManageMenu;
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

  @override
  Widget build(BuildContext context) {
    final repo = widget.repo, tenantId = widget.tenantId;
    return Load<List<Rec>>(
      future: () => repo.openOrders(tenantId),
      live: () => repo.changes(['orders']),
      builder: (c, orders, reload) {
        final newCount = orders.where((o) => o['status'] == 'new').length;
        final unpaidCount = orders.where((o) => o['paid_at'] == null).length;
        final pages = <(String, IconData, Widget Function())>[
          ('طلب جديد', Icons.add_shopping_cart, () => NewOrderTab(repo: repo, tenantId: tenantId, onCreated: reload, menuStamp: menuStamp)),
          ('التحضير', Icons.soup_kitchen_outlined, () => PrepTab(repo: repo, orders: orders, onChanged: reload)),
          ('الكاشير', Icons.point_of_sale, () => CashierTab(repo: repo, orders: orders, onChanged: reload)),
          ('التقرير', Icons.bar_chart, () => ReportTab(repo: repo, tenantId: tenantId, refreshKey: orders.length)),
          if (widget.canManageMenu) ('القائمة', Icons.restaurant_menu, () => MenuTab(repo: repo, tenantId: tenantId)),
          ('حسابي', Icons.person_outline, () => widget.account),
        ];
        final badges = {1: newCount, 2: unpaidCount};
        return Column(children: [
          Expanded(
            child: IndexedStack(index: index, children: [
              for (var i = 0; i < pages.length; i++) visited.contains(i) ? pages[i].$3() : const SizedBox.shrink(),
            ]),
          ),
          NavigationBar(
            selectedIndex: index,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (i) => setState(() {
              if (i == 0 && index != 0) menuStamp++;
              index = i;
              visited.add(i);
            }),
            destinations: [
              for (var i = 0; i < pages.length; i++)
                NavigationDestination(
                  icon: _Badged(count: badges[i] ?? 0, color: i == 1 ? Colors.orange : Colors.green, child: Icon(pages[i].$2)),
                  label: pages[i].$1,
                ),
            ],
          ),
        ]);
      },
    );
  }
}

class _Badged extends StatelessWidget {
  const _Badged({required this.count, required this.color, required this.child});
  final int count;
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) => Badge(isLabelVisible: count > 0, label: Text('$count'), backgroundColor: color, child: child);
}

// ---------------------------------------------------------------- new order

class NewOrderTab extends StatefulWidget {
  const NewOrderTab({super.key, required this.repo, required this.tenantId, required this.onCreated, required this.menuStamp});
  final Repo repo;
  final String tenantId;
  /// Refreshes the kitchen and cashier lists right away (realtime also does it, but must not be the only path).
  final VoidCallback onCreated;
  final int menuStamp;
  @override
  State<NewOrderTab> createState() => _NewOrderTabState();
}

class _NewOrderTabState extends State<NewOrderTab> {
  final cart = Cart();
  final table = TextEditingController();
  final note = TextEditingController();
  bool busy = false;
  late Future<List<Rec>> menuF = widget.repo.menu(widget.tenantId);
  // One key per order attempt: a retry or double tap after a network failure returns the same order.
  // It changes whenever the cart or the fields change, so an edited order is never mistaken for the old one.
  String? attemptKey;

  @override
  void initState() {
    super.initState();
    table.addListener(_edited);
    note.addListener(_edited);
  }

  void _edited() => attemptKey = null;

  void _reloadMenu() => setState(() { menuF = widget.repo.menu(widget.tenantId); });

  @override
  void didUpdateWidget(NewOrderTab old) {
    super.didUpdateWidget(old);
    if (old.menuStamp != widget.menuStamp) _reloadMenu();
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
    super.dispose();
  }

  Future<void> _submit() async {
    if (busy || cart.isEmpty) return;
    setState(() => busy = true);
    try {
      final key = attemptKey ??= _newKey();
      final r = await widget.repo.createOrder(widget.tenantId, table.text, note.text, cart.toLines(), key);
      if (!mounted) return;
      setState(() { cart.clear(); table.clear(); note.clear(); attemptKey = null; });
      widget.onCreated();
      toast(context, 'تم تسجيل الطلب رقم ${r['number']}  •  ${money(r['total'] as num)} ج');
    } catch (e) {
      if (!mounted) return;
      toast(context, e is String ? e : 'تعذر تسجيل الطلب، حاول تاني');
      _reloadMenu(); // the menu or a price may have changed under us
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Rec>>(
      future: menuF,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (s.hasError) return Empty('تعذر تحميل القائمة');
        final menu = s.data!.where((m) => m['active'] == true).toList();
        final price = {for (final m in menu) m['id'] as String: m['price'] as num};
        cart.retainOnly(price.keys.toSet());
        if (menu.isEmpty) return const Empty('القائمة فاضية. ضيف أصناف من تبويب «القائمة» الأول.');
        return Column(children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async { setState(() { menuF = widget.repo.menu(widget.tenantId); }); await menuF; },
              child: GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 190, mainAxisExtent: 96, crossAxisSpacing: 10, mainAxisSpacing: 10),
                itemCount: menu.length,
                itemBuilder: (_, i) {
                  final m = menu[i];
                  final id = m['id'] as String;
                  final q = cart.qtyOf(id);
                  return _MenuTile(
                    name: '${m['name']}', price: m['price'] as num, qty: q,
                    onAdd: () { attemptKey = null; if (!cart.add(id)) toast(context, 'وصلت للحد الأقصى للصنف ده'); setState(() {}); },
                    onRemove: () => setState(() { attemptKey = null; cart.remove(id); }),
                  );
                },
              ),
            ),
          ),
          _CartBar(cart: cart, price: price, table: table, note: note, busy: busy, onSubmit: _submit, onClear: () => setState(() { attemptKey = null; cart.clear(); })),
        ]);
      },
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.name, required this.price, required this.qty, required this.onAdd, required this.onRemove});
  final String name;
  final num price;
  final int qty;
  final VoidCallback onAdd, onRemove;
  @override
  Widget build(BuildContext context) {
    final sel = qty > 0;
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: sel ? cs.primaryContainer : cs.surfaceContainerHighest.withValues(alpha: .5),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onAdd,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
            const Spacer(),
            Row(children: [
              Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('${money(price)} ج', style: TextStyle(color: cs.primary, fontWeight: FontWeight.bold)))),
              const Spacer(),
              if (sel) ...[
                InkWell(onTap: onRemove, borderRadius: BorderRadius.circular(16), child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.remove_circle_outline, size: 24))),
                Text('$qty', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ]),
          ]),
        ),
      ),
    );
  }
}

class _CartBar extends StatelessWidget {
  const _CartBar({required this.cart, required this.price, required this.table, required this.note, required this.busy, required this.onSubmit, required this.onClear});
  final Cart cart;
  final Map<String, num> price;
  final TextEditingController table, note;
  final bool busy;
  final VoidCallback onSubmit, onClear;
  @override
  Widget build(BuildContext context) => Material(
        elevation: 8,
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                SizedBox(width: 96, child: TextField(controller: table, maxLength: 40, decoration: const InputDecoration(labelText: 'طاولة', isDense: true, counterText: '', border: OutlineInputBorder()))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: note, maxLength: 200, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)', isDense: true, counterText: '', border: OutlineInputBorder()))),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                if (!cart.isEmpty) IconButton(onPressed: onClear, icon: const Icon(Icons.delete_outline), tooltip: 'مسح الطلب'),
                Expanded(child: Text(cart.isEmpty ? 'اضغط على الأصناف لإضافتها' : '${cart.itemCount} صنف  •  ${money(cart.total(price))} ج',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: cart.isEmpty ? Colors.grey : null))),
                FilledButton.icon(
                  onPressed: cart.isEmpty || busy ? null : onSubmit,
                  icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
                  label: const Text('تسجيل الطلب'),
                  style: FilledButton.styleFrom(minimumSize: const Size(132, 48)),
                ),
              ]),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------- shared order card

String _ago(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return '';
  final m = DateTime.now().difference(d.toLocal()).inMinutes;
  return m < 1 ? 'دلوقتي' : m < 60 ? 'من $m د' : 'من ${m ~/ 60} س';
}

const _statusLabel = {'new': 'جديد', 'preparing': 'بيتحضّر', 'ready': 'جاهز', 'served': 'اتسلّم'};

Widget _chip(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
      child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );

Widget _payChip(Rec o) => o['paid_at'] == null
    ? _chip('لم يُحصَّل', Colors.red.shade700)
    : _chip(o['payment_method'] == 'card' ? 'اتحصّل بالبطاقة' : 'اتحصّل نقدًا', Colors.green.shade700);

Widget _orderHeader(Rec o, {Widget? trailing}) => Row(children: [
      CircleAvatar(radius: 18, child: Text('${o['number']}', style: const TextStyle(fontWeight: FontWeight.bold))),
      const SizedBox(width: 10),
      Expanded(child: Text(((o['table_label'] ?? '') as String).isEmpty ? 'بدون طاولة' : '${o['table_label']}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
      Text(_ago(o['created_at'] as String?), style: const TextStyle(color: Colors.grey, fontSize: 12)),
      ?trailing,
    ]);

Widget _orderLines(Rec o) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final i in (o['order_items'] as List)) Text('${i['qty']} × ${i['name']}', style: const TextStyle(fontSize: 15)),
        if (((o['note'] ?? '') as String).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('ملاحظة: ${o['note']}', style: const TextStyle(color: Colors.deepOrange))),
      ]),
    );

Future<void> _cancelOrder(BuildContext c, Repo repo, Rec o, VoidCallback done) async {
  final ok = await showDialog<bool>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text('إلغاء الطلب رقم ${o['number']}؟'),
      content: const Text('الطلب الملغي مبيدخلش في التقرير ومينفعش يرجع.'),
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
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final o in list)
        Card(
          color: o['status'] == 'preparing' ? Colors.orange.withValues(alpha: .08) : o['status'] == 'ready' ? Colors.green.withValues(alpha: .08) : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _orderHeader(o, trailing: o['paid_at'] != null ? null : IconButton(onPressed: () => _cancelOrder(context, repo, o, onChanged), icon: const Icon(Icons.close), tooltip: 'إلغاء الطلب')),
              Row(children: [_chip(_statusLabel[o['status']] ?? '', Colors.blueGrey), const SizedBox(width: 6), _payChip(o)]),
              _orderLines(o),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: o['status'] == 'new' ? null : Colors.green),
                onPressed: () => guarded(context, () => repo.setOrderStatus(o['id'] as String, _next[o['status']]!.$1), onChanged),
                child: Text(_next[o['status']]!.$2),
              ),
            ]),
          ),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- cashier

/// Records money collected OUTSIDE the app (cash drawer, card terminal). Nothing is charged from here.
class CashierTab extends StatelessWidget {
  const CashierTab({super.key, required this.repo, required this.orders, required this.onChanged});
  final Repo repo;
  final List<Rec> orders;
  final VoidCallback onChanged;

  Future<void> _record(BuildContext c, Rec o, String method) async {
    final cash = method == 'cash';
    final ok = await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
        title: Text('تسجيل تحصيل ${money(o['total'] as num)} ج ${cash ? 'نقدًا' : 'بالبطاقة'}؟'),
        content: Text(cash
            ? 'الطلب رقم ${o['number']}. سجّل ده بعد ما تستلم الفلوس فعلًا.'
            : 'الطلب رقم ${o['number']}. سجّل ده بعد ما ماكينة البطاقة تأكد العملية. التطبيق مبيسحبش من أي بطاقة.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تم الاستلام'))],
      ),
    );
    if (ok == true && c.mounted) await guarded(c, () => repo.payOrder(o['id'] as String, method), onChanged);
  }

  @override
  Widget build(BuildContext context) {
    final unpaid = orders.where((o) => o['paid_at'] == null).toList();
    return ListView(padding: const EdgeInsets.all(12), children: [
      const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('الكاشير بيسجّل التحصيل بس. الفلوس بتتحصّل نقدًا أو على ماكينة البطاقة برّه التطبيق.', style: TextStyle(color: Colors.grey, fontSize: 12))),
      if (unpaid.isEmpty) const Padding(padding: EdgeInsets.only(top: 60), child: Empty('مفيش طلبات مستنية تحصيل')),
      for (final o in unpaid)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _orderHeader(o),
              Row(children: [_chip(_statusLabel[o['status']] ?? '', Colors.blueGrey)]),
              _orderLines(o),
              Text('${money(o['total'] as num)} ج', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: () => _record(context, o, 'cash'), icon: const Icon(Icons.payments_outlined), label: const Text('نقدًا'))),
                const SizedBox(width: 10),
                Expanded(child: OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: () => _record(context, o, 'card'), icon: const Icon(Icons.credit_card), label: const Text('بطاقة'))),
              ]),
            ]),
          ),
        ),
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

  Future<Rec> _fetch() async {
    final r = await widget.repo.dailyReport(widget.tenantId, day);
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

  Widget _stat(String label, String value, {Color? color, String? sub}) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color))),
            if (sub != null) Text(sub, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [
          // the row is right-to-left in Arabic: the right arrow goes back in time
          IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_right), tooltip: 'اليوم السابق'),
          Expanded(child: Center(child: Text(day == null ? 'اليوم' : '${day!.day}/${day!.month}/${day!.year}', style: Theme.of(context).textTheme.titleMedium))),
          IconButton(onPressed: day == null ? null : () => _shift(1), icon: const Icon(Icons.chevron_left), tooltip: 'اليوم التالي'),
        ]),
        FutureBuilder<Rec>(
          future: f,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
            if (s.hasError) return Column(children: [const Empty('تعذر تحميل التقرير'), TextButton(onPressed: _load, child: const Text('حاول تاني'))]);
            final r = s.data!;
            final paid = r['paid_count'] as int;
            final revenue = r['revenue'] as num;
            final top = (r['top_items'] as List).cast<Map>();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _stat('المحصّل', '${money(revenue)} ج', color: Colors.green.shade700),
              Row(children: [
                Expanded(child: _stat('طلبات مدفوعة', '$paid')),
                Expanded(child: _stat('متوسط الطلب', paid == 0 ? '-' : '${money(revenue / paid)} ج')),
              ]),
              Row(children: [
                Expanded(child: _stat('نقدًا', '${money(r['cash'] as num)} ج')),
                Expanded(child: _stat('بطاقة', '${money(r['card'] as num)} ج')),
              ]),
              Row(children: [
                Expanded(child: _stat('طلبات ملغية', '${r['cancelled_count']}')),
                Expanded(child: _stat('لسه ما اتحصّلش', '${r['unpaid_count']}', sub: '${money(r['unpaid_total'] as num)} ج')),
              ]),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('الأكثر مبيعًا', style: TextStyle(color: Colors.grey)),
                    if (top.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('لا توجد مبيعات في اليوم ده')),
                    for (final t in top) Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [Expanded(child: Text('${t['name']}')), Text('${t['qty']}', style: const TextStyle(fontWeight: FontWeight.bold))])),
                  ]),
                ),
              ),
              const Padding(padding: EdgeInsets.all(8), child: Text('المحصّل = التحصيلات المسجّلة في اليوم ده بتوقيت القاهرة (من منتصف الليل لمنتصف الليل). «لسه ما اتحصّلش» بيعدّ كل الطلبات المفتوحة النهاردة وقبل كده.', style: TextStyle(color: Colors.grey, fontSize: 12))),
            ]);
          },
        ),
      ]);
}

// ---------------------------------------------------------------- menu management

class MenuTab extends StatefulWidget {
  const MenuTab({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  State<MenuTab> createState() => _MenuTabState();
}

class _MenuTabState extends State<MenuTab> {
  late Future<List<Rec>> f = widget.repo.menu(widget.tenantId);
  void _load() => setState(() { f = widget.repo.menu(widget.tenantId); });

  Future<void> _edit(Rec? m) async {
    final name = TextEditingController(text: m == null ? '' : '${m['name']}');
    final price = TextEditingController(text: m == null ? '' : money(m['price'] as num));
    var active = m?['active'] != false;
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(m == null ? 'صنف جديد' : 'تعديل الصنف'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, maxLength: 80, decoration: const InputDecoration(labelText: 'اسم الصنف', counterText: '')),
            TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'السعر (جنيه)')),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: active, title: const Text('متاح للطلب'), onChanged: (v) => set(() => active = v)),
            if (err != null) Text(err!, style: const TextStyle(color: Colors.red)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final p = num.tryParse(price.text.trim().replaceAll(',', '.'));
                if (name.text.trim().isEmpty) { set(() => err = 'اكتب اسم الصنف'); return; }
                if (p == null || p < 0 || p > 100000) { set(() => err = 'السعر لازم يكون رقم من 0 لـ 100000'); return; }
                try {
                  await widget.repo.saveMenuItem(widget.tenantId, m?['id'] as String?, name.text.trim(), p, active);
                  if (ctx.mounted) Navigator.pop(ctx);
                  _load();
                } catch (e) {
                  set(() => err = e is String ? e : 'تعذر حفظ الصنف');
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
  Widget build(BuildContext context) => FutureBuilder<List<Rec>>(
        future: f,
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (s.hasError) return const Empty('تعذر تحميل القائمة');
          final menu = s.data!;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              Expanded(child: Text('قائمة الأصناف', style: Theme.of(c).textTheme.titleMedium)),
              FilledButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: const Text('صنف')),
            ]),
            const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('تغيير السعر مبيأثرش على الطلبات القديمة. الصنف المتوقف بيختفي من شاشة الطلب.', style: TextStyle(color: Colors.grey, fontSize: 12))),
            if (menu.isEmpty) const Empty('لسه مفيش أصناف'),
            for (final m in menu)
              Card(
                child: ListTile(
                  title: Text('${m['name']}', style: TextStyle(color: m['active'] == true ? null : Colors.grey)),
                  subtitle: Text('${money(m['price'] as num)} ج${m['active'] == true ? '' : '  •  متوقف'}'),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => _edit(m),
                ),
              ),
          ]);
        },
      );
}
