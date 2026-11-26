import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import 'catalog_admin.dart';
import 'new_order.dart';
import 'common.dart';
import '../theme.dart';

/// Daily flow for a restaurant or cafe: take the order, prepare it, collect payment, read the day.
/// The server owns prices, numbering and status rules; this screen only drives it.
/// Fulfilment (new, preparing, ready, served) and payment are independent: an order can be paid
/// first (counter) or after it is served (table). Payment only RECORDS money collected outside the app.
class OrderFlow extends StatefulWidget {
  const OrderFlow({super.key, required this.repo, required this.tenantId, required this.canManageMenu, required this.hasInventory, required this.hasRecipes, required this.account});
  final Repo repo;
  final String tenantId;
  final bool canManageMenu;
  /// Tenant has the inventory module: raw materials, recipes and stock.
  final bool hasInventory;
  /// Tenant also has the recipes module: recipe lines per product and automatic stock deduction.
  final bool hasRecipes;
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
          ('طلب جديد', Icons.add_shopping_cart, () => NewOrderTab(repo: repo, tenantId: tenantId, hasRecipes: widget.hasRecipes, onCreated: reload, menuStamp: menuStamp)),
          ('التحضير', Icons.soup_kitchen_outlined, () => PrepTab(repo: repo, orders: orders, onChanged: reload)),
          ('الكاشير', Icons.point_of_sale, () => CashierTab(repo: repo, orders: orders, onChanged: reload)),
          ('التقرير', Icons.bar_chart, () => ReportTab(repo: repo, tenantId: tenantId, refreshKey: orders.length)),
          if (widget.canManageMenu) ('القائمة', Icons.restaurant_menu, () => CatalogAdmin(repo: repo, tenantId: tenantId, hasInventory: widget.hasInventory, hasRecipes: widget.hasRecipes)),
          ('حسابي', Icons.person_outline, () => widget.account),
        ];
        final badges = {1: newCount, 2: unpaidCount};
        return Column(children: [
          Expanded(
            child: TabFade(
              trigger: index,
              child: IndexedStack(index: index, children: [
                for (var i = 0; i < pages.length; i++) visited.contains(i) ? pages[i].$3() : const SizedBox.shrink(),
              ]),
            ),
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
                  icon: _Badged(count: badges[i] ?? 0, color: i == 1 ? Ds.accent : Ds.danger, child: Icon(pages[i].$2)),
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
      decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
    );

Color _statusTone(String? s) => switch (s) { 'new' => Ds.info, 'preparing' => Ds.warn, 'ready' => Ds.success, _ => Ds.muted };

Widget _payChip(Rec o) => o['paid_at'] == null
    ? _chip('لم يُحصَّل', Ds.danger)
    : _chip(o['payment_method'] == 'card' ? 'اتحصّل بالبطاقة' : 'اتحصّل نقدًا', Ds.success);

Widget _orderHeader(Rec o, {Widget? trailing}) => Row(children: [
      CircleAvatar(radius: 19, backgroundColor: Ds.primarySoft, foregroundColor: Ds.primaryDark, child: FittedBox(child: Padding(padding: const EdgeInsets.all(4), child: Text('${o['number']}', style: const TextStyle(fontWeight: FontWeight.w800))))),
      const SizedBox(width: 10),
      Expanded(child: Text(((o['table_label'] ?? '') as String).isEmpty ? 'بدون طاولة' : '${o['table_label']}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
      Text(_ago(o['created_at'] as String?), style: const TextStyle(color: Ds.muted, fontSize: 12)),
      ?trailing,
    ]);

Widget _orderLines(Rec o) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final i in (o['order_items'] as List)) Text('${i['qty']} × ${i['name']}', style: const TextStyle(fontSize: 15)),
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
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final o in list)
        Reveal(index: list.indexOf(o), child: Card(
          clipBehavior: Clip.antiAlias,
          child: Container(
            decoration: BoxDecoration(border: BorderDirectional(start: BorderSide(color: _statusTone(o['status'] as String?), width: 5))),
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _orderHeader(o, trailing: o['paid_at'] != null ? null : IconButton(onPressed: () => _cancelOrder(context, repo, o, onChanged), icon: const Icon(Icons.close), tooltip: 'إلغاء الطلب')),
              Row(children: [_chip(_statusLabel[o['status']] ?? '', _statusTone(o['status'] as String?)), const SizedBox(width: 6), _payChip(o)]),
              _orderLines(o),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: o['status'] == 'new' ? null : Ds.success),
                onPressed: () => guarded(context, () => repo.setOrderStatus(o['id'] as String, _next[o['status']]!.$1), onChanged),
                child: Text(_next[o['status']]!.$2),
              ),
            ]),
          ),
        )),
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
      const Notice('الكاشير بيسجّل التحصيل بس. الفلوس بتتحصّل نقدًا أو على ماكينة البطاقة برّه التطبيق.'),
      if (unpaid.isEmpty) const Padding(padding: EdgeInsets.only(top: 60), child: Empty('مفيش طلبات مستنية تحصيل')),
      for (final o in unpaid)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _orderHeader(o),
              Row(children: [_chip(_statusLabel[o['status']] ?? '', Ds.muted)]),
              _orderLines(o),
              Text('${money(o['total'] as num)} ج', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Ds.primaryDark)),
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

  Widget _stat(String label, String value, {Color? color, String? sub, IconData? icon, bool hero = false}) => Card(
        color: hero ? Ds.primary : null,
        child: Padding(
          padding: EdgeInsets.all(hero ? 18 : 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (icon != null) ...[Icon(icon, size: 16, color: hero ? Colors.white70 : Ds.muted), const SizedBox(width: 6)],
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: hero ? Colors.white70 : Ds.muted, fontWeight: FontWeight.w600))),
            ]),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: TextStyle(fontSize: hero ? 34 : 24, fontWeight: FontWeight.w800, color: hero ? Colors.white : (color ?? Ds.ink)))),
            if (sub != null) Text(sub, style: TextStyle(color: hero ? Colors.white70 : Ds.muted, fontSize: 12)),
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
              _stat('المحصّل', '${money(revenue)} ج', icon: Icons.account_balance_wallet_outlined, hero: true),
              Row(children: [
                Expanded(child: _stat('طلبات مدفوعة', '$paid', icon: Icons.receipt_long_outlined)),
                Expanded(child: _stat('متوسط الطلب', icon: Icons.trending_up, paid == 0 ? '-' : '${money(revenue / paid)} ج')),
              ]),
              Row(children: [
                Expanded(child: _stat('نقدًا', '${money(r['cash'] as num)} ج', icon: Icons.payments_outlined)),
                Expanded(child: _stat('بطاقة', '${money(r['card'] as num)} ج', icon: Icons.credit_card)),
              ]),
              Row(children: [
                Expanded(child: _stat('طلبات ملغية', '${r['cancelled_count']}', icon: Icons.cancel_outlined)),
                Expanded(child: _stat('لسه ما اتحصّلش', '${r['unpaid_count']}', icon: Icons.hourglass_empty, color: Ds.warn, sub: '${money(r['unpaid_total'] as num)} ج')),
              ]),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('الأكثر مبيعًا', style: TextStyle(color: Ds.muted)),
                    if (top.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('لا توجد مبيعات في اليوم ده')),
                    for (final t in top) Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [Expanded(child: Text('${t['name']}')), Text('${t['qty']}', style: const TextStyle(fontWeight: FontWeight.bold))])),
                  ]),
                ),
              ),
              const Padding(padding: EdgeInsets.all(8), child: Text('المحصّل = التحصيلات المسجّلة في اليوم ده بتوقيت القاهرة (من منتصف الليل لمنتصف الليل). «لسه ما اتحصّلش» بيعدّ كل الطلبات المفتوحة النهاردة وقبل كده.', style: TextStyle(color: Ds.muted, fontSize: 12))),
            ]);
          },
        ),
      ]);
}
