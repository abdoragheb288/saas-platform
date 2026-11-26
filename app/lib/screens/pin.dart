import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../theme.dart';
import 'common.dart';

/// Every person sets their own PIN. Only a hash is stored. Managers use theirs to approve large discounts and refunds.
Future<void> showSetPin(BuildContext context, Repo repo, String tenantId) async {
  final pin = TextEditingController();
  final ok = await showModalBottomSheet<bool>(
    context: context, isScrollControlled: true,
    builder: (ctx) => SafeArea(child: Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(ctx).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('رقمي السري', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('من 4 لـ 6 أرقام. بيتحفظ مشفّر ومحدش يقدر يشوفه، حتى إحنا. لو نسيته اعمل واحد جديد.', textAlign: TextAlign.center, style: TextStyle(color: Ds.muted, fontSize: 12.5)),
        const SizedBox(height: 12),
        TextField(controller: pin, obscureText: true, keyboardType: TextInputType.number, maxLength: 6, textAlign: TextAlign.center, decoration: const InputDecoration(labelText: 'الرقم السري الجديد')),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
      ]),
    )),
  );
  if (ok == true && context.mounted) {
    await guarded(context, () => repo.setMyPin(tenantId, pin.text.trim()), () { if (context.mounted) showSuccessCheck(context, label: 'تم الحفظ'); });
  }
  pin.dispose();
}

/// Asks a manager to approve one action on one order. Returns the approval id, or null when cancelled.
Future<String?> askApproval(BuildContext context, Repo repo, String tenantId, String orderId, String action) async {
  final approvers = await repo.listApprovers(tenantId);
  if (!context.mounted) return null;
  if (approvers.isEmpty) { toast(context, 'مفيش مدير ضابط رقم سري لسه. المدير يضبطه من الصفحة الرئيسية'); return null; }
  var who = approvers.first['user_id'] as String;
  final pin = TextEditingController();
  String? err;
  final res = await showModalBottomSheet<String>(
    context: context, isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) => SafeArea(child: Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 18 + MediaQuery.of(ctx).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('موافقة مدير', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final a in approvers) ChoiceChip(label: Text('${a['label']}'), selected: who == a['user_id'], labelStyle: TextStyle(fontWeight: FontWeight.w600, color: who == a['user_id'] ? Colors.white : Ds.ink), onSelected: (_) => set(() => who = a['user_id'] as String))]),
        const SizedBox(height: 8),
        TextField(controller: pin, obscureText: true, keyboardType: TextInputType.number, maxLength: 6, textAlign: TextAlign.center, decoration: InputDecoration(labelText: 'الرقم السري للمدير', errorText: err)),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), onPressed: () async {
          try {
            final r = await repo.requestApproval(orderId, action, who, pin.text.trim());
            if (r['ok'] == true) { if (ctx.mounted) Navigator.pop(ctx, r['approval'] as String); return; }
            set(() => err = switch (r['reason']) { 'locked' => 'الرقم اتقفل 5 دقايق بعد محاولات غلط', 'no_pin' => 'المدير ده لسه ضابطش رقم سري', _ => 'الرقم غلط' });
          } catch (e) {
            set(() => err = e is String ? e : 'تعذر تنفيذ العملية');
          }
        }, child: const Text('موافقة')),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')),
      ]),
    ))),
  );
  pin.dispose();
  return res;
}
