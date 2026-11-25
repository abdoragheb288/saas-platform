import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import 'common.dart';

class TeamPage extends StatelessWidget {
  const TeamPage({super.key, required this.repo});
  final Repo repo;
  @override
  Widget build(BuildContext context) => Load<List<List<Rec>>>(
        future: () async => [await repo.staff(), await repo.roles(), await repo.invites()],
        builder: (c, d, reload) {
          final staff = d[0], roles = d[1], inv = d[2];
          return ListView(padding: const EdgeInsets.all(20), children: [
            Row(children: [
              Expanded(child: Text('فريق الإدارة', style: Theme.of(c).textTheme.headlineSmall)),
              OutlinedButton.icon(onPressed: () => _role(c, null, reload), icon: const Icon(Icons.add), label: const Text('دور جديد')),
              const SizedBox(width: 8),
              FilledButton.icon(onPressed: roles.isEmpty ? null : () => _invite(c, roles, reload), icon: const Icon(Icons.person_add), label: const Text('إضافة عضو')),
            ]),
            const SizedBox(height: 12),
            Card(child: Column(children: [for (final s in staff) ListTile(
              leading: CircleAvatar(child: Icon(s['is_owner'] == true ? Icons.shield : Icons.person)),
              title: Text('${(s['profiles'] as Map?)?['email'] ?? s['user_id']}'),
              subtitle: Text(s['is_owner'] == true ? 'المالك - كل الصلاحيات' : '${(s['platform_roles'] as Map?)?['name'] ?? ''}'),
              trailing: s['is_owner'] == true ? null : Switch(value: s['active'] == true, onChanged: (v) => guarded(c, () => repo.setStaffActive(s['user_id'], s['role_id'], v), reload)),
            )])),
            for (final i in inv) ListTile(leading: const Icon(Icons.mail_outline), title: Text('${i['email']}'), subtitle: Text('دعوة معلقة - ${(i['platform_roles'] as Map?)?['name'] ?? ''}')),
            const SizedBox(height: 24),
            Text('الأدوار والصلاحيات', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final r in roles) Card(child: ListTile(
              title: Text('${r['name']}'),
              subtitle: Wrap(spacing: 6, children: [for (final p in (r['permissions'] as List)) Chip(label: Text(allPermissions[p] ?? '$p', style: const TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact)]),
              trailing: IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _role(c, r, reload)),
            )),
          ]);
        },
      );

  void _invite(BuildContext c, List<Rec> roles, VoidCallback reload) {
    final email = TextEditingController();
    var role = roles.first['id'] as String;
    showDialog(context: c, builder: (_) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
      title: const Text('إضافة عضو إدارة'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: email, decoration: const InputDecoration(labelText: 'البريد الإلكتروني')),
        DropdownButtonFormField<String>(initialValue: role, decoration: const InputDecoration(labelText: 'الدور'), items: [for (final r in roles) DropdownMenuItem(value: r['id'] as String, child: Text('${r['name']}'))], onChanged: (v) => set(() => role = v!)),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () { if (!email.text.contains('@')) return; Navigator.pop(ctx); guarded(c, () => repo.inviteStaff(email.text.trim(), role), reload); }, child: const Text('إضافة'))],
    )));
  }

  void _role(BuildContext c, Rec? r, VoidCallback reload) {
    final name = TextEditingController(text: r?['name'] as String? ?? '');
    final sel = <String>{...(r?['permissions'] as List? ?? []).cast<String>()};
    showDialog(context: c, builder: (_) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
      title: Text(r == null ? 'دور جديد' : 'تعديل الدور'),
      content: SizedBox(width: 380, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم الدور')),
        for (final e in allPermissions.entries) CheckboxListTile(dense: true, value: sel.contains(e.key), title: Text(e.value), onChanged: (v) => set(() => v! ? sel.add(e.key) : sel.remove(e.key))),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () { if (name.text.trim().isEmpty) return; Navigator.pop(ctx); guarded(c, () => repo.saveRole(r?['id'], name.text.trim(), sel.toList()), reload); }, child: const Text('حفظ'))],
    )));
  }
}
