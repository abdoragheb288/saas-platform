import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../theme.dart';
import 'common.dart';

/// Platform admin only: subscription and upgrade requests, approved by hand.
class RequestsPage extends StatelessWidget {
  const RequestsPage({super.key, required this.repo, required this.me});
  final Repo repo;
  final Me me;
  static const _kind = {'new': 'اشتراك جديد', 'upgrade': 'طلب ترقية'};
  static Widget _chip(String s) {
    final (t, bg, fg) = switch (s) { 'approved' => ('تمت الموافقة', Ds.successSoft, Ds.success), 'rejected' => ('مرفوض', Ds.dangerSoft, Ds.danger), _ => ('في الانتظار', Ds.warnSoft, Ds.warn) };
    return Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)), child: Text(t, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 12)));
  }
  @override
  Widget build(BuildContext context) => Load<List<Rec>>(
        future: () async => [...await repo.subscriptionRequests(), ...(me.can('subscriptions.view') || me.can('subscriptions.edit') ? [{'_plans': await repo.plans()}] : <Rec>[])],
        builder: (c, all, reload) {
          var list = all;
          final plans = <String, String>{for (final p in (list.where((r) => r['_plans'] != null).expand((r) => (r['_plans'] as List).cast<Map>()))) '${p['code']}': '${p['name']}'};
          list = list.where((r) => r['_plans'] == null).toList();
          if (list.isEmpty) return const Center(child: Text('مفيش طلبات'));
          final canDecide = me.can('subscriptions.edit');
          return ListView(padding: const EdgeInsets.all(12), children: [
            for (final r in list) Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${_kind[r['kind']] ?? r['kind']} - ${r['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                  _chip('${r['status']}'),
                ]),
                const SizedBox(height: 4),
                Text('الباقة: ${plans[r['plan_code']] ?? r['plan_code'] ?? '-'}   موبايل: ${r['phone'] ?? '-'}', style: const TextStyle(color: Ds.muted, fontSize: 13)),
                if ((r['email'] ?? '') != '') Text('${r['email']}', style: const TextStyle(color: Ds.muted, fontSize: 13)),
                if ((r['business_type'] ?? '') != '') Text('النشاط: ${r['business_type']}', style: const TextStyle(color: Ds.muted, fontSize: 13)),
                if ((r['message'] ?? '') != '') Text('${r['message']}', style: const TextStyle(fontSize: 13)),
                if (r['status'] == 'pending' && canDecide) Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [
                  FilledButton(onPressed: () => guarded(c, () => repo.decideRequest('${r['id']}', true, ''), reload), child: const Text('موافقة')),
                  const SizedBox(width: 8),
                  OutlinedButton(onPressed: () => guarded(c, () => repo.decideRequest('${r['id']}', false, ''), reload), child: const Text('رفض')),
                ])),
              ]),
            ),
          ]);
        },
      );
}
