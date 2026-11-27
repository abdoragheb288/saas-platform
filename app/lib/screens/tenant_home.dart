import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import 'common.dart';
import '../theme.dart';
import 'order_flow.dart';
import '../features.dart';
import 'sales_admin.dart';
import 'pin.dart';
import 'ticket_thread.dart';
import 'settings_page.dart';
import 'plans_showcase.dart';
import 'onboarding_page.dart';

const _moduleNames = {'cashier': 'الكاشير', 'inventory': 'المخزون', 'recipes': 'الوصفات', 'purchasing': 'المشتريات', 'stocktake': 'الجرد', 'payroll': 'الرواتب', 'central_warehouse': 'المخزن المركزي'};

class TenantHome extends StatelessWidget {
  const TenantHome({super.key, required this.repo, required this.me, required this.onSignOut, this.onBack});
  final Repo repo;
  final Me me;
  final VoidCallback onSignOut;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('حساب النشاط'), actions: [
          if (onBack != null) TextButton(onPressed: onBack, child: const Text('رجوع لإدارة المنصة')),
          IconButton(onPressed: onSignOut, icon: const Icon(Icons.logout), tooltip: 'خروج'),
        ]),
        body: Load<List<Rec>>(
          future: () async {
            final l = await repo.myTenants();
            if (l.isEmpty) return l;
            final first = Map<String, dynamic>.from(l.first);
            first['my_perms'] = await repo.myPerms((first['tenants'] as Map)['id'] as String);
            return [first, ...l.skip(1)];
          },
          builder: (c, list, reload) {
            if (list.isEmpty) return _Create(repo: repo, onDone: reload);
            final t = list.first['tenants'] as Map;
            final sub = (t['subscriptions'] is List ? ((t['subscriptions'] as List).isEmpty ? null : (t['subscriptions'] as List).first) : t['subscriptions']) as Map?;
            final mods = (t['tenant_modules'] as List? ?? const []).cast<Map>();
            final hasCashier = mods.any((m) => m['module_code'] == 'cashier' && m['enabled'] == true);
            final hasInventory = mods.any((m) => m['module_code'] == 'inventory' && m['enabled'] == true);
            final hasRecipes = hasInventory && mods.any((m) => m['module_code'] == 'recipes' && m['enabled'] == true);
            final account = ListView(padding: const EdgeInsets.all(20), children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF312E81), Color(0xFF12142B)]), borderRadius: BorderRadius.circular(Ds.rCard + 6), boxShadow: Ds.e2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${t['name']}', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)), child: StatusChip(t['status'])),
                    Text('الباقة: ${(sub?['plans'] as Map?)?['name'] ?? '-'}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)), child: StatusChip(sub?['status'])),
                  ]),
                ]),
              ),
              if (t['status'] == 'suspended') const Padding(padding: EdgeInsets.only(top: 12), child: Notice('الحساب موقوف. تواصل مع الدعم.', kind: 'danger')),
              const SizedBox(height: 4),
              const SizedBox(height: 20),
              Text('الوحدات', style: Theme.of(c).textTheme.titleMedium),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
                child: Column(children: [
                  for (final (i, m) in _moduleNames.entries.indexed) ...[
                    if (i > 0) const Divider(indent: 16, endIndent: 16),
                    Builder(builder: (_) {
                      final on = m.key == 'inventory' || m.key == 'cashier' || (m.key == 'recipes' && hasRecipes);
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Row(children: [
                          Container(width: 36, height: 36, decoration: BoxDecoration(color: on ? Ds.primarySoft : Ds.alt, borderRadius: BorderRadius.circular(12)), child: Icon(on ? Icons.check_rounded : Icons.lock_outline, size: 19, color: on ? Ds.primary : Ds.muted)),
                          const SizedBox(width: 12),
                          Expanded(child: Text(m.value, style: TextStyle(fontWeight: FontWeight.w600, color: on ? Ds.ink : Ds.muted))),
                          Text(on ? 'متاح' : 'غير متاح بعد', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: on ? Ds.primary : Ds.muted)),
                        ]),
                      );
                    }),
                  ],
                ]),
              ),
              const Padding(padding: EdgeInsets.only(top: 6), child: Text('المتاح في هذه النسخة التجريبية: التصنيفات والمنتجات، المواد الخام وحركة المخزون (والوصفات لو باقتك فيها وحدة الوصفات)، مسار الطلب والتحضير والكاشير وتقرير اليوم. باقي الوحدات لم تُبنَ بعد.', style: TextStyle(color: Ds.muted, fontSize: 12))),
              const SizedBox(height: 24),
              if (t['status'] == 'active' && !(hasCashier && hasInventory)) ItemsCard(repo: repo, tenantId: t['id']),
              const SizedBox(height: 16),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(list.first['role']))
                Padding(padding: const EdgeInsets.only(bottom: 16), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.settings_outlined), title: const Text('إدارة النشاط', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('المستخدمين والمميزات والمصروفات وإعدادات نشاطك بس', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => SettingsPage(repo: repo, tenantId: t['id'] as String, role: list.first['role'] as String, off: Features.of(c).off))),
                )),
              if (t['status'] == 'active' && list.first['role'] == 'owner')
                Padding(padding: const EdgeInsets.only(bottom: 16), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.workspace_premium_outlined), title: const Text('الباقات والترقية', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('شوف اللي بيفتحه كل باقة واطلب الترقية', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => PlansShowcase(repo: repo, tenantId: t['id'] as String, currentPlanName: (sub?['plans'] as Map?)?['name'] as String?))),
                )),
              if (t['status'] == 'active' && Features.of(c).on('pin'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.pin_outlined), title: const Text('رقمي السري', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(list.first['role'] == 'staff' ? 'بيستخدمه المدير للموافقة على خصم كبير أو مرتجع' : 'بتوافق بيه على خصم كبير أو مرتجع من الكاشير', style: const TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => showSetPin(c, repo, t['id'] as String),
                )),
              if (t['status'] == 'active' && list.first['role'] == 'staff' && Features.of(c).on('pin'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.assignment_return_outlined), title: const Text('مرتجع بموافقة مدير', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('المدير يدخل رقمه السري لكل مرتجع', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => RefundPage(repo: repo, tenantId: t['id'] as String, viaApproval: true))),
                )),
              if (t['status'] == 'active') TicketsCard(repo: repo, tenantId: t['id']),
            ]);
            if (t['status'] != 'active' || !hasCashier) return account;
            final ts = t['tenant_settings'];
            final businessType = (ts is Map ? ts['business_type'] : (ts is List && ts.isNotEmpty ? ts.first['business_type'] : null)) as String? ?? 'restaurant';
            return OrderFlow(
              repo: repo,
              tenantId: t['id'],
              businessType: businessType,
              canManageMenu: const ['owner', 'manager'].contains(list.first['role']),
              perms: ((list.first['my_perms'] as List?) ?? memberPerms.keys.toList()).cast<String>().toSet(),
              hasInventory: hasInventory,
              hasRecipes: hasRecipes,
              account: account,
            );
          },
        ),
      );
}

class _Create extends StatefulWidget {
  const _Create({required this.repo, required this.onDone});
  final Repo repo;
  final VoidCallback onDone;
  @override
  State<_Create> createState() => _CreateState();
}

class _CreateState extends State<_Create> {
  final name = TextEditingController();
  String type = 'restaurant';
  static const _types = {'restaurant': 'مطعم', 'cafe': 'كافيه', 'clothing': 'ملابس', 'perfume': 'عطور', 'attar': 'عطارة', 'supermarket': 'سوبر ماركت', 'other': 'آخر'};
  @override
  Widget build(BuildContext context) => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: Card(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('ابدأ بإنشاء حساب نشاطك (تجربة 14 يوم)'),
        const SizedBox(height: 12),
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم النشاط', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        const Align(alignment: AlignmentDirectional.centerStart, child: Text('نوع النشاط')),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final e in _types.entries) ChoiceChip(label: Text(e.value), selected: type == e.key, labelStyle: TextStyle(fontWeight: FontWeight.w600, color: type == e.key ? Colors.white : Ds.ink), onSelected: (_) => setState(() => type = e.key))]),
        const SizedBox(height: 12),
        FilledButton(onPressed: () { if (name.text.trim().isEmpty) return; guarded(context, () async { final id = await widget.repo.createTenant(name.text.trim(), 'basic', businessType: type); await widget.repo.applyPreset(id); if (context.mounted) await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => OnboardingPage(repo: widget.repo, tenantId: id, businessName: name.text.trim()))); }, widget.onDone); }, child: const Text('إنشاء')),
      ])))));
}

class ItemsCard extends StatelessWidget {
  const ItemsCard({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  Widget build(BuildContext context) => Load<List<Rec>>(
        future: () => repo.items(tenantId),
        builder: (c, items, reload) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text('أصناف المخزون', style: Theme.of(c).textTheme.titleMedium)), FilledButton.icon(onPressed: () => _add(c, reload), icon: const Icon(Icons.add), label: const Text('صنف'))]),
          if (items.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد أصناف بعد', style: TextStyle(color: Ds.muted))),
          for (final i in items) ListTile(dense: true, title: Text('${i['name']}'), trailing: Text('${i['qty']} ${i['unit'] ?? ''}')),
        ]))),
      );

  void _add(BuildContext c, VoidCallback reload) {
    final n = TextEditingController(), q = TextEditingController(text: '0');
    showDialog(context: c, builder: (ctx) => AlertDialog(
      title: const Text('صنف جديد'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: n, decoration: const InputDecoration(labelText: 'الاسم')),
        TextField(controller: q, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الكمية')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () { final v = num.tryParse(q.text); if (n.text.trim().isEmpty || v == null) return; Navigator.pop(ctx); guarded(c, () => repo.addItem(tenantId, n.text.trim(), v), reload); }, child: const Text('حفظ'))],
    ));
  }
}

class TicketsCard extends StatelessWidget {
  const TicketsCard({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  Widget build(BuildContext context) => Load<List<dynamic>>(
        future: () async => [await repo.tenantTickets(tenantId), await repo.ticketUnread()],
        live: () => repo.changes(['ticket_messages', 'support_tickets']),
        builder: (c, d, reload) {
          final tk = (d[0] as List).cast<Rec>();
          final unread = d[1] as Map<String, int>;
          return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text('الدعم الفني', style: Theme.of(c).textTheme.titleMedium)), OutlinedButton.icon(onPressed: () => _new(c, reload), icon: const Icon(Icons.add), label: const Text('تذكرة جديدة'))]),
          if (tk.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد تذاكر', style: TextStyle(color: Ds.muted))),
          if (tk.isNotEmpty) Builder(builder: (_) { autoOpenTicket(c, repo, tk.first, staff: false, canReply: true); return const SizedBox.shrink(); }),
          for (final x in tk) ListTile(dense: true, title: Text('${x['subject']}'), leading: StatusChip(x['status']),
              trailing: (unread[x['id']] ?? 0) > 0 ? UnreadBadge(unread[x['id']]!) : null,
              onTap: () async { await showTicketThread(c, repo, x, staff: false, canReply: x['status'] != 'closed'); reload(); }),
        ])));
        },
      );

  void _new(BuildContext c, VoidCallback reload) {
    final s = TextEditingController(), b = TextEditingController();
    showDialog(context: c, builder: (ctx) => AlertDialog(
      title: const Text('تذكرة دعم جديدة'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: s, decoration: const InputDecoration(labelText: 'الموضوع')),
        TextField(controller: b, maxLines: 3, decoration: const InputDecoration(labelText: 'التفاصيل')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () { if (s.text.trim().isEmpty) return; Navigator.pop(ctx); guarded(c, () => repo.openTicket(tenantId, s.text.trim(), b.text.trim()), reload); }, child: const Text('إرسال'))],
    ));
  }
}
