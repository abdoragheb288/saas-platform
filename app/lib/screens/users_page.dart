import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../theme.dart';
import 'common.dart';

/// Owner only: add users, pick what each one can see and do, switch them off or remove them.
/// The server checks every permission, so hiding a tab here is only the visible half.
class UsersPage extends StatelessWidget {
  const UsersPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  static String permsLabel(List? perms) => perms == null ? 'كل الصلاحيات' : perms.isEmpty ? 'بدون صلاحيات' : perms.map((p) => memberPerms[p] ?? '$p').join(' - ');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المستخدمين والصلاحيات')),
        body: Load<Rec>(
          future: () => repo.membersList(tenantId),
          builder: (c, d, reload) {
            final members = (d['members'] as List).cast<Map>();
            final invites = (d['invites'] as List).cast<Map>();
            return ListView(padding: const EdgeInsets.all(16), children: [
              FilledButton.icon(onPressed: () => _edit(c, null, reload), icon: const Icon(Icons.person_add_alt_1), label: const Text('إضافة مستخدم')),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
                child: Column(children: [
                  for (final (i, m) in members.indexed) ...[
                    if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
                    ListTile(
                      leading: CircleAvatar(backgroundColor: Ds.primarySoft, child: Icon(m['role'] == 'owner' ? Icons.shield_outlined : m['role'] == 'manager' ? Icons.badge_outlined : Icons.person_outline, color: Ds.primary)),
                      title: Text('${(m['name'] ?? '').toString().isEmpty ? (m['email'] ?? '') : m['name']}', style: TextStyle(fontWeight: FontWeight.w700, color: m['active'] == false ? Ds.muted : Ds.ink)),
                      subtitle: Text(m['role'] == 'owner' ? 'المالك - كل الصلاحيات' : m['role'] == 'manager' ? 'مدير - كل الصلاحيات' : '${m['active'] == false ? 'موقوف - ' : ''}${permsLabel(m['perms'] as List?)}', style: const TextStyle(fontSize: 12)),
                      trailing: m['role'] == 'staff' ? const Icon(Icons.chevron_left) : null,
                      onTap: m['role'] == 'staff' ? () => _edit(c, m, reload) : null,
                    ),
                  ],
                ]),
              ),
              if (invites.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('دعوات منتظرة', style: Theme.of(c).textTheme.titleMedium),
                const Padding(padding: EdgeInsets.only(top: 4, bottom: 8), child: Text('هتتفعّل أول ما صاحب الإيميل يسجّل ويتوافق على حسابه', style: TextStyle(fontSize: 12, color: Ds.muted))),
                Container(
                  decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
                  child: Column(children: [
                    for (final i in invites)
                      ListTile(
                        leading: const Icon(Icons.mail_outline),
                        title: Text('${i['email']}', textDirection: TextDirection.ltr, textAlign: TextAlign.start),
                        subtitle: Text(permsLabel(i['perms'] as List?), style: const TextStyle(fontSize: 12)),
                        trailing: IconButton(tooltip: 'إلغاء الدعوة', icon: const Icon(Icons.close), onPressed: () => guarded(c, () => repo.removeInvite(tenantId, '${i['id']}'), reload)),
                      ),
                  ]),
                ),
              ],
              const SizedBox(height: 24),
              const Text('الصلاحيات بتتطبّق من السيرفر، يعني اللي مالوش صلاحية مش هيقدر ينفذ حتى لو فتح التطبيق.', style: TextStyle(fontSize: 12, color: Ds.muted, height: 1.6)),
            ]);
          },
        ),
      );

  void _edit(BuildContext c, Map? m, VoidCallback reload) {
    final isNew = m == null;
    final email = TextEditingController(text: '${m?['email'] ?? ''}');
    final pass = TextEditingController();
    final name = TextEditingController(text: '${m?['name'] ?? ''}');
    final sel = <String>{...((m?['perms'] as List?)?.cast<String>() ?? (isNew ? memberPresets['كاشير']! : memberPerms.keys))};
    var active = m?['active'] != false;
    showModalBottomSheet<void>(
      context: c,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(isNew ? 'مستخدم جديد' : 'تعديل المستخدم', style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 12),
          if (isNew) ...[
            TextField(controller: email, keyboardType: TextInputType.emailAddress, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'الإيميل', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: pass, obscureText: true, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'كلمة السر (8 حروف على الأقل)', hintText: 'الموظف هيدخل بيها على طول', border: OutlineInputBorder())),
            const SizedBox(height: 10),
          ] else
            Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('${m['email']}', textDirection: TextDirection.ltr, style: const TextStyle(color: Ds.muted))),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم (اختياري)', border: OutlineInputBorder())),
          const SizedBox(height: 14),
          const Text('ابدأ من دور جاهز', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in memberPresets.entries)
              ActionChip(label: Text(e.key), onPressed: () => set(() { sel..clear()..addAll(e.value); })),
          ]),
          const SizedBox(height: 10),
          for (final e in memberPerms.entries)
            SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(e.value), value: sel.contains(e.key), onChanged: (v) => set(() { v ? sel.add(e.key) : sel.remove(e.key); })),
          if (!isNew) SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('الحساب شغال'), subtitle: const Text('لو اتقفل مش هيقدر يدخل على النشاط', style: TextStyle(fontSize: 12)), value: active, onChanged: (v) => set(() => active = v)),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () {
              if (isNew && (email.text.trim().isEmpty || pass.text.length < 8)) return;
              final perms = sel.toList();
              Navigator.pop(ctx);
              guarded(c, () async {
                if (isNew) {
                  await repo.createTenantStaff(tenantId, email.text.trim(), pass.text, name.text.trim(), perms);
                  if (c.mounted) toast(c, 'اتضاف المستخدم ويقدر يدخل على طول');
                } else {
                  await repo.setMember(tenantId, '${m['user_id']}', perms, name.text.trim(), active);
                }
              }, reload);
            },
            child: Text(isNew ? 'إضافة' : 'حفظ'),
          ),
          if (!isNew) TextButton(
            onPressed: () {
              final np = TextEditingController();
              showDialog<void>(context: ctx, builder: (d) => AlertDialog(
                title: const Text('كلمة سر جديدة'),
                content: TextField(controller: np, obscureText: true, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'كلمة السر الجديدة (8 حروف على الأقل)', border: OutlineInputBorder())),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d), child: const Text('لأ')),
                  FilledButton(onPressed: () {
                    Navigator.pop(d);
                    guarded(c, () async {
                      await repo.resetTenantStaffPassword(tenantId, '${m['user_id']}', np.text);
                      if (c.mounted) toast(c, 'اتغيّرت كلمة السر ولازم يدخل من جديد');
                    }, reload);
                  }, child: const Text('تغيير')),
                ],
              ));
            },
            child: const Text('تغيير كلمة السر'),
          ),
          if (!isNew) TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(context: ctx, builder: (d) => AlertDialog(
                title: const Text('حذف المستخدم؟'),
                content: const Text('هيتشال من النشاط وحسابه هيتمسح. طلباته القديمة فاضلة زي ما هي.'),
                actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لأ')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف'))],
              ));
              if (ok != true || !ctx.mounted) return;
              Navigator.pop(ctx);
              guarded(c, () => repo.deleteTenantStaff(tenantId, '${m['user_id']}'), reload);
            },
            child: const Text('حذف المستخدم', style: TextStyle(color: Ds.danger)),
          ),
        ])),
      )),
    );
  }
}
