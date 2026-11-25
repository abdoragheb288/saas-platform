import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import 'common.dart';
import 'ticket_thread.dart';

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key, required this.repo, required this.me});
  final Repo repo;
  final Me me;
  @override
  Widget build(BuildContext context) => Load<Rec>(
        future: repo.stats,
        builder: (c, s, _) {
          final narrow = MediaQuery.of(c).size.width < 600;
          Widget card(String t, String v, IconData i, Color col) => SizedBox(
                width: narrow ? MediaQuery.of(c).size.width - 40 : 220,
                child: Card(child: Padding(padding: const EdgeInsets.all(18), child: Row(children: [
                  CircleAvatar(backgroundColor: col.withValues(alpha: .12), child: Icon(i, color: col)),
                  const SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(v, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)), Text(t, style: const TextStyle(color: Colors.grey))])),
                ]))),
              );
          return ListView(padding: const EdgeInsets.all(20), children: [
            Text('نظرة عامة', style: Theme.of(c).textTheme.headlineSmall),
            const SizedBox(height: 16),
            Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.start, children: [
              card('إجمالي العملاء', '${s['tenants']}', Icons.storefront, Colors.teal),
              card('عملاء نشطين', '${s['active']}', Icons.check_circle_outline, Colors.green),
              card('موقوفين', '${s['suspended']}', Icons.block, Colors.red),
              card('فترة تجريبية', '${s['trial']}', Icons.hourglass_bottom, Colors.orange),
              if (me.can('subscriptions.view')) card('اشتراكات مدفوعة', '${s['paying']}', Icons.payments_outlined, Colors.blue),
              if (me.can('subscriptions.view')) card('إيراد شهري (جنيه)', '${s['mrr']}', Icons.trending_up, Colors.indigo),
              if (me.can('support.view')) card('تذاكر دعم مفتوحة', '${s['open_tickets']}', Icons.support_agent, Colors.deepOrange),
            ]),
            const SizedBox(height: 12),
            const Text('الإيراد محسوب من أسعار الباقات المبدئية للاختبار فقط.', style: TextStyle(color: Colors.grey, fontSize: 12)),
          ]);
        },
      );
}

class CustomersPage extends StatelessWidget {
  const CustomersPage({super.key, required this.repo, required this.me});
  final Repo repo;
  final Me me;
  @override
  Widget build(BuildContext context) => Load<List<List<Rec>>>(
        future: () async => [await repo.tenants(), if (me.can('subscriptions.view') || me.can('subscriptions.edit')) await repo.plans() else <Rec>[]],
        builder: (c, d, reload) {
          final t = d[0], plans = d[1];
          if (t.isEmpty) return const Empty('لا يوجد عملاء بعد');
          return ListView(padding: const EdgeInsets.all(20), children: [
            Text('العملاء (${t.length})', style: Theme.of(c).textTheme.headlineSmall),
            const SizedBox(height: 12),
            Card(child: LayoutBuilder(builder: (ctx, bc) => SingleChildScrollView(scrollDirection: Axis.horizontal, child: ConstrainedBox(constraints: BoxConstraints(minWidth: bc.maxWidth), child: DataTable(
              columnSpacing: 28,
              columns: const [DataColumn(label: Text('النشاط')), DataColumn(label: Text('الحالة')), DataColumn(label: Text('الباقة')), DataColumn(label: Text('الاشتراك')), DataColumn(label: Text('ينتهي')), DataColumn(label: Text('إجراءات'))],
              rows: [for (final x in t) DataRow(cells: [
                DataCell(Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                DataCell(StatusChip(x['status'])),
                DataCell(Text('${x['plan_name'] ?? '-'}')),
                DataCell(StatusChip(x['sub_status'])),
                DataCell(Text((x['period_end'] ?? '-').toString().split('T').first)),
                DataCell(Row(children: [
                  if (me.can('customers.edit')) TextButton(
                    onPressed: () => guarded(c, () => repo.setTenantStatus(x['id'], x['status'] == 'active' ? 'suspended' : 'active'), reload),
                    child: Text(x['status'] == 'active' ? 'إيقاف' : 'تفعيل')),
                  if (me.can('subscriptions.edit') && plans.isNotEmpty) TextButton(onPressed: () => _editSub(c, x, plans, reload), child: const Text('الاشتراك')),
                ])),
              ])],
            ))))),
          ]);
        },
      );

  void _editSub(BuildContext c, Rec t, List<Rec> plans, VoidCallback reload) {
    var plan = t['plan_id'] as String?;
    var st = (t['sub_status'] as String?) ?? 'trial';
    showDialog(context: c, builder: (_) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
      title: Text('اشتراك ${t['name']}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(initialValue: plan, decoration: const InputDecoration(labelText: 'الباقة'), items: [for (final p in plans) DropdownMenuItem(value: p['id'] as String, child: Text('${p['name']} - ${p['price_egp']}'))], onChanged: (v) => set(() => plan = v)),
        DropdownButtonFormField<String>(initialValue: st, decoration: const InputDecoration(labelText: 'الحالة'), items: [for (final s in ['trial', 'active', 'past_due', 'canceled']) DropdownMenuItem(value: s, child: Text(statusAr(s)))], onChanged: (v) => set(() => st = v!)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () { Navigator.pop(ctx); guarded(c, () => repo.setSubscription(t['id'], plan!, st), reload); }, child: const Text('حفظ')),
      ],
    )));
  }
}

class PlansPage extends StatelessWidget {
  const PlansPage({super.key, required this.repo, required this.me});
  final Repo repo;
  final Me me;
  @override
  Widget build(BuildContext context) => Load<List<Rec>>(
        future: repo.plans,
        builder: (c, plans, reload) => ListView(padding: const EdgeInsets.all(20), children: [
          Text('الباقات', style: Theme.of(c).textTheme.headlineSmall),
          const SizedBox(height: 4),
          const Text('كل الأسعار مبدئية للاختبار وليست عرض بيع.', style: TextStyle(color: Colors.orange)),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 12, children: [for (final p in plans) SizedBox(width: 300, child: Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p['name']}', style: Theme.of(c).textTheme.titleLarge),
            Text('${p['price_egp']} جنيه / شهر', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('الوحدات: ${(p['modules'] as List).join('، ')}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
            Text('الحدود: ${(p['limits'] as Map).entries.map((e) => '${e.key}=${e.value}').join('، ')}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
            if (me.can('plans.edit')) Align(alignment: AlignmentDirectional.centerEnd, child: TextButton(onPressed: () => _price(c, p, reload), child: const Text('تعديل السعر'))),
          ]))))]),
        ]),
      );

  void _price(BuildContext c, Rec p, VoidCallback reload) {
    final ctl = TextEditingController(text: '${p['price_egp']}');
    showDialog(context: c, builder: (ctx) => AlertDialog(
      title: Text('سعر ${p['name']}'),
      content: TextField(controller: ctl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'جنيه / شهر')),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () { final v = num.tryParse(ctl.text); if (v == null || v < 0) return; Navigator.pop(ctx); guarded(c, () => repo.savePlan({'id': p['id'], 'price_egp': v}), reload); }, child: const Text('حفظ'))],
    ));
  }
}

class TicketsPage extends StatelessWidget {
  const TicketsPage({super.key, required this.repo, required this.me});
  final Repo repo;
  final Me me;
  @override
  Widget build(BuildContext context) => Load<List<Rec>>(
        future: repo.tickets,
        builder: (c, t, reload) => t.isEmpty ? const Empty('لا توجد تذاكر دعم') : ListView(padding: const EdgeInsets.all(20), children: [
          Text('الدعم', style: Theme.of(c).textTheme.headlineSmall),
          if (t.isNotEmpty) Builder(builder: (_) { autoOpenTicket(c, repo, t.first, staff: true, canReply: me.can('support.edit')); return const SizedBox.shrink(); }),
          for (final x in t) Card(child: ListTile(
            title: Text('${x['subject']}'),
            subtitle: Text('${(x['tenants'] as Map?)?['name'] ?? ''}  •  ${(x['created_at'] ?? '').toString().split('T').first}'),
            leading: StatusChip(x['status']),
            onTap: () => showTicketThread(c, repo, x, staff: true, canReply: me.can('support.edit')),
            trailing: me.can('support.edit') ? PopupMenuButton<String>(onSelected: (s) => guarded(c, () => repo.setTicketStatus(x['id'], s), reload), itemBuilder: (_) => [for (final s in ['open', 'pending', 'closed']) PopupMenuItem(value: s, child: Text(statusAr(s)))]) : null,
          )),
        ]),
      );
}

class AuditPage extends StatelessWidget {
  const AuditPage({super.key, required this.repo});
  final Repo repo;
  @override
  Widget build(BuildContext context) => Load<List<Rec>>(
        future: repo.audit,
        builder: (c, a, _) => ListView(padding: const EdgeInsets.all(20), children: [
          Text('سجل العمليات الإدارية', style: Theme.of(c).textTheme.headlineSmall),
          const Text('كل تغيير مسجل باسم من قام به ولا يمكن تعديله أو حذفه.', style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 12),
          Card(child: Column(children: [for (final x in a) ListTile(dense: true,
            leading: const Icon(Icons.history, size: 18),
            title: Text('${x['actor_email'] ?? 'النظام'} - ${x['action']} - ${x['table_name']}'),
            subtitle: Text('${x['at']}'.replaceFirst('T', ' ').split('.').first))])),
        ]),
      );
}
