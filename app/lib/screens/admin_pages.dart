import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import 'common.dart';
import '../theme.dart';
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
                width: narrow ? (MediaQuery.of(c).size.width - 52) / 2 : 220,
                child: Reveal(child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(width: 38, height: 38, decoration: BoxDecoration(color: col.withValues(alpha: .11), borderRadius: BorderRadius.circular(12)), child: Icon(i, size: 20, color: col)),
                    const SizedBox(height: 14),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, height: 1.1))),
                    const SizedBox(height: 2),
                    Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ds.muted, fontSize: 13, fontWeight: FontWeight.w500)),
                  ]),
                )),
              );
          return ListView(padding: const EdgeInsets.all(20), children: [
            Text('نظرة عامة', style: Theme.of(c).textTheme.headlineSmall),
            const SizedBox(height: 16),
            if (me.can('customers.view')) ...[AccountsCard(repo: repo, me: me), const SizedBox(height: 16)],
            Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.start, children: [
              card('إجمالي العملاء', '${s['tenants']}', Icons.storefront, Ds.primary),
              card('عملاء نشطين', '${s['active']}', Icons.check_circle_outline, Ds.success),
              card('موقوفين', '${s['suspended']}', Icons.block, Ds.danger),
              card('فترة تجريبية', '${s['trial']}', Icons.hourglass_bottom, Ds.warn),
              if (me.can('subscriptions.view')) card('اشتراكات مدفوعة', '${s['paying']}', Icons.payments_outlined, Ds.info),
              if (me.can('subscriptions.view')) card('إيراد شهري (جنيه)', '${s['mrr']}', Icons.trending_up, Ds.info),
              if (me.can('support.view')) card('تذاكر دعم مفتوحة', '${s['open_tickets']}', Icons.support_agent, Ds.warn),
            ]),
            const SizedBox(height: 12),
            const Text('الإيراد محسوب من أسعار الباقات المبدئية للاختبار فقط.', style: TextStyle(color: Ds.muted, fontSize: 12)),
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
        live: () => repo.changes(['tenants', 'subscriptions']),
        future: () async => [await repo.tenants(), if (me.can('subscriptions.view') || me.can('subscriptions.edit')) await repo.plans() else <Rec>[]],
        builder: (c, d, reload) {
          final t = d[0], plans = d[1];
          return ListView(padding: const EdgeInsets.all(20), children: [
            AccountsCard(repo: repo, me: me),
            const SizedBox(height: 20),
            Text('العملاء (${t.length})', style: Theme.of(c).textTheme.headlineSmall),
            const SizedBox(height: 12),
            if (t.isEmpty) const Empty('لا يوجد عملاء بعد'),
            if (t.isNotEmpty)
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

const _moduleLabels = {'cashier': 'الكاشير', 'inventory': 'المخزون', 'recipes': 'الوصفات', 'purchasing': 'المشتريات', 'stocktake': 'الجرد', 'central_warehouse': 'المخزن المركزي', 'payroll': 'الرواتب'};

class PlansPage extends StatelessWidget {
  const PlansPage({super.key, required this.repo, required this.me});
  final Repo repo;
  final Me me;
  @override
  Widget build(BuildContext context) => Load<List<Rec>>(
        future: repo.plans,
        builder: (c, plans, reload) => ListView(padding: const EdgeInsets.all(20), children: [
          Row(children: [
            Expanded(child: Text('الباقات', style: Theme.of(c).textTheme.headlineSmall)),
            if (me.can('plans.edit')) FilledButton.icon(onPressed: () => _edit(c, null, reload), icon: const Icon(Icons.add), label: const Text('باقة جديدة')),
          ]),
          const SizedBox(height: 4),
          const Text('كل الأسعار مبدئية للاختبار وليست عرض بيع.', style: TextStyle(color: Ds.warn)),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 12, children: [for (final p in plans) SizedBox(width: 300, child: Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text('${p['name']}', style: Theme.of(c).textTheme.titleLarge)), if (p['active'] != true) const StatusChip('canceled')]),
            Text('${p['price_egp']} جنيه / شهر', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('الوحدات: ${(p['modules'] as List).map((m) => _moduleLabels[m] ?? m).join('، ')}', style: const TextStyle(fontSize: 12, color: Ds.muted)),
            Text('الحدود: ${(p['limits'] as Map).entries.map((e) => '${e.key}=${e.value}').join('، ')}', style: const TextStyle(fontSize: 12, color: Ds.muted)),
            if (me.can('plans.edit')) Align(alignment: AlignmentDirectional.centerEnd, child: TextButton(onPressed: () => _edit(c, p, reload), child: const Text('تعديل'))),
          ]))))]),
        ]),
      );

  void _edit(BuildContext c, Rec? p, VoidCallback reload) {
    final isNew = p == null;
    final code = TextEditingController(text: '${p?['code'] ?? ''}');
    final name = TextEditingController(text: '${p?['name'] ?? ''}');
    final price = TextEditingController(text: '${p?['price_egp'] ?? ''}');
    final limits = TextEditingController(text: p == null ? '' : (p['limits'] as Map).entries.map((e) => '${e.key}=${e.value}').join('\n'));
    final mods = <String>{...((p?['modules'] as List?) ?? const []).cast<String>()};
    var active = p?['active'] != false;
    String? err;
    showDialog(context: c, builder: (_) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
      title: Text(isNew ? 'باقة جديدة' : 'تعديل ${p['name']}'),
      content: SizedBox(width: 380, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (isNew) TextField(controller: code, decoration: const InputDecoration(labelText: 'الكود (حروف إنجليزية صغيرة وأرقام، لا يتغير بعد الإنشاء)')),
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم الباقة')),
        TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'جنيه / شهر (مبدئي)')),
        TextField(controller: limits, maxLines: 3, decoration: const InputDecoration(labelText: 'الحدود، سطر لكل حد مثل users=5')),
        for (final m in _moduleLabels.entries) CheckboxListTile(dense: true, value: mods.contains(m.key), title: Text(m.value), onChanged: (v) => set(() => v! ? mods.add(m.key) : mods.remove(m.key))),
        SwitchListTile(dense: true, value: active, title: const Text('الباقة متاحة للعملاء الجدد'), onChanged: (v) => set(() => active = v)),
        if (err != null) Text(err!, style: const TextStyle(color: Ds.danger)),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () {
          final v = num.tryParse(price.text);
          if (name.text.trim().isEmpty || v == null || v < 0) { set(() => err = 'راجع الاسم والسعر'); return; }
          if (isNew && !RegExp(r'^[a-z][a-z0-9_]{2,30}$').hasMatch(code.text.trim())) { set(() => err = 'الكود غير صالح'); return; }
          final lim = <String, dynamic>{};
          for (final line in limits.text.split('\n')) {
            if (line.trim().isEmpty) continue;
            final kv = line.split('=');
            final n = kv.length == 2 ? num.tryParse(kv[1].trim()) : null;
            if (n == null || kv[0].trim().isEmpty) { set(() => err = 'صيغة الحدود: اسم=رقم'); return; }
            lim[kv[0].trim()] = n;
          }
          Navigator.pop(ctx);
          guarded(c, () => repo.savePlan({
            if (!isNew) 'id': p['id'] else 'code': code.text.trim(),
            'name': name.text.trim(), 'price_egp': v, 'limits': lim, 'modules': mods.toList(), 'active': active,
          }), reload);
        }, child: const Text('حفظ')),
      ],
    )));
  }
}

class TicketsPage extends StatefulWidget {
  const TicketsPage({super.key, required this.repo, required this.me});
  final Repo repo;
  final Me me;
  @override
  State<TicketsPage> createState() => _TicketsPageState();
}

class _TicketsPageState extends State<TicketsPage> {
  String filter = 'all'; // all | mine | unassigned
  @override
  Widget build(BuildContext context) {
    final repo = widget.repo, me = widget.me;
    return Load<List<dynamic>>(
        future: () async => [await repo.tickets(), await repo.ticketUnread(), await repo.supportAgents()],
        live: () => repo.changes(['ticket_messages', 'support_tickets']),
        builder: (c, d, reload) {
          final all = (d[0] as List).cast<Rec>();
          final unread = d[1] as Map<String, int>;
          final agents = {for (final a in (d[2] as List).cast<Rec>()) a['user_id'] as String: '${a['name']}'};
          final t = all.where((x) => filter == 'all' || (filter == 'mine' ? x['assigned_to'] == me.id : x['assigned_to'] == null)).toList();
          if (all.isEmpty) return const Empty('لا توجد تذاكر دعم');
          return ListView(padding: const EdgeInsets.all(20), children: [
            Text('الدعم', style: Theme.of(c).textTheme.headlineSmall),
            const Text('تتحدث القائمة والمحادثات لحظيا بدون تحديث الصفحة.', style: TextStyle(color: Ds.muted, fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final f in const {'all': 'الكل', 'mine': 'تذاكري', 'unassigned': 'غير معيّنة'}.entries)
                ChoiceChip(label: Text(f.value), selected: filter == f.key, labelStyle: TextStyle(fontWeight: FontWeight.w600, color: filter == f.key ? Colors.white : Ds.ink), onSelected: (_) => setState(() => filter = f.key)),
            ]),
            Builder(builder: (_) { if (t.isNotEmpty) autoOpenTicket(c, repo, t.first, staff: true, canReply: me.can('support.edit')); return const SizedBox.shrink(); }),
            if (t.isEmpty) const Empty('لا توجد تذاكر في هذا العرض'),
            for (final x in t) Card(child: ListTile(
              title: Text('${x['subject']}', style: TextStyle(fontWeight: (unread[x['id']] ?? 0) > 0 ? FontWeight.w800 : FontWeight.w500)),
              subtitle: Text('${(x['tenants'] as Map?)?['name'] ?? ''}  •  ${(x['created_at'] ?? '').toString().split('T').first}  •  ${x['assigned_to'] == null ? 'غير معيّنة' : 'المسؤول: ${agents[x['assigned_to']] ?? '-'}'}'),
              leading: StatusChip(x['status']),
              onTap: () async {
                await showTicketThread(c, repo, x, staff: true, canReply: me.can('support.edit'));
                reload();
              },
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if ((unread[x['id']] ?? 0) > 0) UnreadBadge(unread[x['id']]!),
                if (me.can('support.edit')) PopupMenuButton<String>(
                  tooltip: 'إجراءات',
                  onSelected: (s) {
                    if (s.startsWith('assign:')) {
                      final v = s.substring(7);
                      guarded(c, () => repo.assignTicket(x['id'], v.isEmpty ? null : v), reload);
                    } else {
                      guarded(c, () => repo.setTicketStatus(x['id'], s), reload);
                    }
                  },
                  itemBuilder: (_) => [
                    for (final s in ['open', 'pending', 'closed']) PopupMenuItem(value: s, child: Text('الحالة: ${statusAr(s)}')),
                    const PopupMenuDivider(),
                    for (final a in agents.entries) PopupMenuItem(value: 'assign:${a.key}', child: Text('تعيين إلى ${a.value}')),
                    const PopupMenuItem(value: 'assign:', child: Text('إلغاء التعيين')),
                  ]),
              ]),
            )),
          ]);
        },
      );
  }
}

class AuditPage extends StatelessWidget {
  const AuditPage({super.key, required this.repo});
  final Repo repo;
  @override
  Widget build(BuildContext context) => Load<List<Rec>>(
        future: repo.audit,
        builder: (c, a, _) => ListView(padding: const EdgeInsets.all(20), children: [
          Text('سجل العمليات الإدارية', style: Theme.of(c).textTheme.headlineSmall),
          const Text('كل تغيير مسجل باسم من قام به ولا يمكن تعديله أو حذفه.', style: TextStyle(color: Ds.muted)),
          const SizedBox(height: 12),
          Card(child: Column(children: [for (final x in a) ListTile(dense: true,
            leading: const Icon(Icons.history, size: 18),
            title: Text('${x['actor_email'] ?? 'النظام'} - ${x['action']} - ${x['table_name']}'),
            subtitle: Text('${x['at']}'.replaceFirst('T', ' ').split('.').first))])),
        ]),
      );
}

/// New sign-ups wait here for the owner's decision (no email activation).
class AccountsCard extends StatelessWidget {
  const AccountsCard({super.key, required this.repo, required this.me});
  final Repo repo;
  final Me me;
  @override
  Widget build(BuildContext context) => Load<List<List<Rec>>>(
        live: () => repo.changes(['profiles']),
        future: () async => [await repo.accounts(), if (me.isOwner) await repo.invites() else <Rec>[], if (me.isOwner) await repo.staff() else <Rec>[]],
        builder: (c, d, reload) {
          final invited = {for (final i in d[1]) '${i['email']}'.toLowerCase(): (i['platform_roles'] as Map?)?['name']};
          final staffEmails = {for (final s in d[2]) '${(s['profiles'] as Map?)?['email']}'.toLowerCase()};
          final all = d[0].where((a) => a['id'] != me.id && !staffEmails.contains('${a['email']}'.toLowerCase())).toList();
          final pending = all.where((a) => a['status'] == 'pending').toList();
          final others = all.where((a) => a['status'] != 'pending').toList();
          Widget row(Rec a) {
            final role = invited['${a['email']}'.toLowerCase()];
            final st = a['status'];
            return ListTile(
              dense: true,
              leading: CircleAvatar(radius: 16, child: Icon(st == 'pending' ? Icons.hourglass_top : (st == 'rejected' ? Icons.block : Icons.person), size: 16)),
              title: Text('${a['email']}'),
              subtitle: Text([
                if ('${a['full_name'] ?? ''}'.isNotEmpty) '${a['full_name']}',
                '${a['created_at'] ?? ''}'.split('T').first,
                if (role != null) 'مدعو كموظف: $role (يقرر المالك فقط)',
              ].join('  •  ')),
              trailing: !me.can('customers.edit') ? null : Wrap(spacing: 6, children: [
                if (st != 'approved') FilledButton(onPressed: () => guarded(c, () => repo.decideAccount(a['id'], 'approved'), reload), child: Text(st == 'pending' ? 'تفعيل' : 'إعادة تفعيل')),
                if (st != 'rejected') OutlinedButton(onPressed: () => guarded(c, () => repo.decideAccount(a['id'], 'rejected'), reload), child: Text(st == 'pending' ? 'رفض' : 'حظر')),
              ]),
            );
          }
          return Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
              Text('طلبات الحسابات الجديدة', style: Theme.of(c).textTheme.titleMedium),
              const SizedBox(width: 8),
              if (pending.isNotEmpty) UnreadBadge(pending.length),
            ])),
            if (pending.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد طلبات بانتظار التفعيل', style: TextStyle(color: Ds.muted))),
            for (final a in pending) row(a),
            if (others.isNotEmpty) ExpansionTile(title: Text('كل الحسابات (${others.length})'), children: [for (final a in others) row(a)]),
          ])));
        },
      );
}

class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key, required this.repo});
  final Repo repo;
  @override
  Widget build(BuildContext context) => Load<Rec>(
        future: repo.reportSummary,
        live: () => repo.changes(['tenants', 'subscriptions', 'support_tickets', 'profiles']),
        builder: (c, r, _) {
          Map m(String k) => (r[k] as Map?) ?? const {};
          Widget block(String title, Map data, {String Function(String)? label}) => SizedBox(width: 300, child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (data.isEmpty) const Text('لا بيانات', style: TextStyle(color: Ds.muted)),
                for (final e in data.entries) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [Expanded(child: Text(label == null ? statusAr('${e.key}') : label('${e.key}'))), Text('${e.value}', style: const TextStyle(fontWeight: FontWeight.bold))])),
              ]))));
          String acc(String k) => const {'pending': 'بانتظار التفعيل', 'approved': 'مفعّل', 'rejected': 'محظور'}[k] ?? k;
          return ListView(padding: const EdgeInsets.all(20), children: [
            Text('التقارير', style: Theme.of(c).textTheme.headlineSmall),
            const Text('ملخص تجميعي بدون بيانات عملاء فردية. الإيراد محسوب من أسعار الباقات المبدئية للاختبار.', style: TextStyle(color: Ds.muted, fontSize: 12)),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              block('العملاء حسب الحالة', m('tenants_by_status')),
              block('الاشتراكات', m('subs_by_status')),
              block('العملاء حسب الباقة', m('tenants_by_plan'), label: (k) => k),
              block('التذاكر', m('tickets_by_status')),
              block('الحسابات', m('accounts_by_status'), label: acc),
              block('تسجيلات آخر 6 شهور', m('signups_by_month'), label: (k) => k),
              block('مؤشرات', {'إيراد شهري مبدئي (جنيه)': r['mrr_provisional_egp'] ?? 0, 'تذاكر مفتوحة بدون مسؤول': r['open_unassigned_tickets'] ?? 0}, label: (k) => k),
            ]),
          ]);
        },
      );
}
