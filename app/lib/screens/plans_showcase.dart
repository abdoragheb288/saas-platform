import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../theme.dart';
import 'common.dart';

const planModuleNames = {'cashier': 'الكاشير', 'inventory': 'المخزون', 'recipes': 'الوصفات', 'purchasing': 'المشتريات', 'stocktake': 'الجرد', 'payroll': 'الرواتب', 'central_warehouse': 'المخزن المركزي'};
const planLimitNames = {'users': 'مستخدمين', 'branches': 'فروع', 'items': 'أصناف', 'orders': 'طلبات', 'prep_screens': 'شاشات تحضير', 'employees': 'موظف'};

/// What a plan gives, its price (plans.price_egp, edited by the platform owner only), and what the next plan unlocks.
/// Business side only: it lists plans and records an upgrade request. The platform admin approves it by hand.
class PlansShowcase extends StatelessWidget {
  const PlansShowcase({super.key, required this.repo, required this.tenantId, required this.currentPlanName, this.embedded = false});
  final Repo repo;
  final String tenantId;
  final String? currentPlanName;
  final bool embedded;

  static String limitText(MapEntry e) => '${e.value} ${planLimitNames[e.key] ?? e.key}';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الباقات')),
        body: Load<List<dynamic>>(
          future: () async => [await repo.plans(), await repo.myRequests(tenantId)],
          builder: (c, d, reload) {
            final plans = (d[0] as List).cast<Map>().where((p) => p['active'] != false).toList()..sort((a, b) => (a['price_egp'] as num).compareTo(b['price_egp'] as num));
            final reqs = (d[1] as List).cast<Map>();
            final pending = reqs.where((r) => r['status'] == 'pending').toList();
            final curIdx = plans.indexWhere((p) => p['name'] == currentPlanName);
            return ListView(padding: const EdgeInsets.all(16), children: [
              if (pending.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice('طلب الترقية للباقة ${plans.where((p) => p['code'] == pending.first['plan_code']).map((p) => p['name']).firstOrNull ?? ''} قيد المراجعة. هنتواصل معاك.', kind: 'info')),
              for (final (i, p) in plans.indexed) _PlanCard(
                plan: p,
                prev: i > 0 ? plans[i - 1] : null,
                state: i == curIdx ? 'current' : (curIdx >= 0 && i < curIdx) ? 'lower' : 'upgrade',
                pendingCode: pending.isEmpty ? null : '${pending.first['plan_code']}',
                onRequest: () => _request(c, p, reload),
              ),
              const Padding(padding: EdgeInsets.only(top: 8), child: Text('مفيش دفع أونلاين دلوقتي: بتبعت الطلب وبنفعّل الباقة بعد التواصل معاك.', style: TextStyle(fontSize: 12, color: Ds.muted, height: 1.6))),
              if (reqs.any((r) => r['status'] != 'pending')) ...[
                const SizedBox(height: 16),
                Text('طلبات سابقة', style: Theme.of(c).textTheme.titleMedium),
                for (final r in reqs.where((r) => r['status'] != 'pending')) ListTile(dense: true, title: Text('${plans.where((p) => p['code'] == r['plan_code']).map((p) => p['name']).firstOrNull ?? r['plan_code']}'), trailing: Text(r['status'] == 'approved' ? 'تمت الموافقة' : 'مرفوض', style: TextStyle(fontWeight: FontWeight.w700, color: r['status'] == 'approved' ? Ds.success : Ds.danger)), subtitle: Text('${r['decision_note'] ?? ''}')),
              ],
            ]);
          },
        ),
      );

  void _request(BuildContext c, Map p, VoidCallback reload) {
    final phone = TextEditingController(), note = TextEditingController();
    showDialog<void>(context: c, builder: (ctx) => AlertDialog(
      title: Text('طلب ترقية إلى ${p['name']}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'رقم موبايل للتواصل', border: OutlineInputBorder())),
        const SizedBox(height: 10),
        TextField(controller: note, maxLines: 3, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)', border: OutlineInputBorder())),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () {
          if (phone.text.trim().length < 8) return;
          Navigator.pop(ctx);
          guarded(c, () async {
            await repo.requestUpgrade(tenantId, '${p['code']}', phone.text.trim(), note.text.trim());
            if (c.mounted) toast(c, 'اتبعت الطلب');
          }, reload);
        }, child: const Text('إرسال الطلب')),
      ],
    ));
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, required this.prev, required this.state, required this.pendingCode, required this.onRequest});
  final Map plan;
  final Map? prev;
  final String state; // current | lower | upgrade
  final String? pendingCode;
  final VoidCallback onRequest;
  @override
  Widget build(BuildContext context) {
    final mods = (plan['modules'] as List).cast<String>();
    final prevMods = (prev?['modules'] as List?)?.cast<String>() ?? const <String>[];
    final newMods = mods.where((m) => !prevMods.contains(m)).toList();
    final limits = (plan['limits'] as Map).entries.toList();
    final isCur = state == 'current';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Ds.card,
        borderRadius: BorderRadius.circular(Ds.rCard),
        boxShadow: Ds.e1,
        border: Border.all(color: isCur ? Ds.primary : Colors.transparent, width: 2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${plan['name']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
          if (isCur) Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: Ds.primarySoft, borderRadius: BorderRadius.circular(20)), child: const Text('باقتك الحالية', style: TextStyle(color: Ds.primary, fontWeight: FontWeight.w700, fontSize: 12))),
        ]),
        Text('${(plan['price_egp'] as num).toStringAsFixed(0)} ج.م', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Ds.primary)),
        const SizedBox(height: 10),
        if (state == 'upgrade' && prev != null && newMods.isNotEmpty) ...[
          Text('بيفتح لك زيادة على ${prev!['name']}', style: const TextStyle(fontWeight: FontWeight.w700, color: Ds.primary)),
          const SizedBox(height: 6),
          for (final m in newMods) _row(Icons.lock_open_rounded, planModuleNames[m] ?? m, Ds.primary),
          const Divider(height: 22),
        ],
        for (final m in mods) _row(Icons.check_rounded, planModuleNames[m] ?? m, Ds.success),
        for (final l in limits) _row(Icons.tune_rounded, PlansShowcase.limitText(l), Ds.muted),
        if (state == 'upgrade') ...[
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: pendingCode == plan['code']
              ? const OutlinedButton(onPressed: null, child: Text('طلبك قيد المراجعة'))
              : FilledButton(onPressed: pendingCode != null ? null : onRequest, child: const Text('اطلب الترقية'))),
        ],
      ]),
    );
  }

  Widget _row(IconData i, String t, Color c) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [Icon(i, size: 18, color: c), const SizedBox(width: 8), Expanded(child: Text(t, style: const TextStyle(fontSize: 14)))]));
}
