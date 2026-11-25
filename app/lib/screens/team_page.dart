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
              FilledButton.icon(onPressed: roles.isEmpty ? null : () => _create(c, roles, reload), icon: const Icon(Icons.person_add), label: const Text('إنشاء حساب موظف')),
            ]),
            const SizedBox(height: 12),
            Card(child: Column(children: [for (final s in staff) ListTile(
              leading: CircleAvatar(child: Icon(s['is_owner'] == true ? Icons.shield : Icons.person)),
              title: Text('${(s['profiles'] as Map?)?['email'] ?? s['user_id']}'),
              isThreeLine: s['is_owner'] != true,
              subtitle: Text(s['is_owner'] == true ? 'المالك - كل الصلاحيات' : '${(s['platform_roles'] as Map?)?['name'] ?? ''}${(s['tasks'] ?? '').toString().isEmpty ? '' : ' - المهام: ${s['tasks']}'}\nالصفحات المتاحة: ${_pages(s)}'),
              trailing: s['is_owner'] == true ? null : Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'تعديل الصلاحيات والمهام', icon: const Icon(Icons.tune), onPressed: () => _edit(c, s, roles, reload)),
                IconButton(tooltip: 'تغيير كلمة المرور', icon: const Icon(Icons.key), onPressed: () => _reset(c, s)),
                Switch(value: s['active'] == true, onChanged: (v) => guarded(c, () => repo.setStaffActive(s['user_id'], s['role_id'], v), reload)),
              ]),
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

  List<String> _perms(Rec s) => ((s['permissions'] ?? (s['platform_roles'] as Map?)?['permissions'] ?? []) as List).cast<String>();
  String _pages(Rec s) { final p = _perms(s); return p.isEmpty ? 'لا شيء' : p.map((x) => allPermissions[x] ?? x).join('، '); }

  void _create(BuildContext c, List<Rec> roles, VoidCallback reload) {
    final email = TextEditingController(), pass = TextEditingController(), name = TextEditingController(), tasks = TextEditingController();
    var role = roles.first['id'] as String;
    var sel = <String>{...((roles.first['permissions'] as List).cast<String>())};
    var hide = true;
    showDialog(context: c, builder: (_) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
      title: const Text('إنشاء حساب موظف'),
      content: SizedBox(width: 400, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم')),
        TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'البريد الإلكتروني')),
        TextField(controller: pass, obscureText: hide, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(labelText: 'كلمة المرور (10 أحرف على الأقل بحروف وأرقام)', suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility : Icons.visibility_off), onPressed: () => set(() => hide = !hide)))),
        TextField(controller: tasks, decoration: const InputDecoration(labelText: 'المهام (اختياري)')),
        DropdownButtonFormField<String>(initialValue: role, decoration: const InputDecoration(labelText: 'الدور (قالب الصلاحيات)'), items: [for (final r in roles) DropdownMenuItem(value: r['id'] as String, child: Text('${r['name']}'))], onChanged: (v) => set(() { role = v!; sel = {...((roles.firstWhere((r) => r['id'] == v)['permissions'] as List).cast<String>())}; })),
        const SizedBox(height: 8), const Align(alignment: AlignmentDirectional.centerStart, child: Text('الصفحات والصلاحيات المسموحة لهذا الشخص')),
        for (final e in allPermissions.entries) CheckboxListTile(dense: true, value: sel.contains(e.key), title: Text(e.value), onChanged: (v) => set(() => v! ? sel.add(e.key) : sel.remove(e.key))),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () {
          if (!email.text.contains('@') || pass.text.length < 10) return;
          final e = email.text.trim(), p = pass.text, n = name.text.trim(), t = tasks.text.trim(), l = sel.toList();
          pass.clear(); Navigator.pop(ctx);
          guarded(c, () => repo.createStaff(e, p, n, role, l, t), reload);
        }, child: const Text('إنشاء'))],
    )));
  }

  void _edit(BuildContext c, Rec s, List<Rec> roles, VoidCallback reload) {
    final tasks = TextEditingController(text: '${s['tasks'] ?? ''}');
    var role = s['role_id'] as String;
    final sel = <String>{..._perms(s)};
    var active = s['active'] == true;
    showDialog(context: c, builder: (_) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
      title: Text('صلاحيات ${(s['profiles'] as Map?)?['email'] ?? ''}'),
      content: SizedBox(width: 400, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: tasks, decoration: const InputDecoration(labelText: 'المهام')),
        DropdownButtonFormField<String>(initialValue: role, decoration: const InputDecoration(labelText: 'الدور'), items: [for (final r in roles) DropdownMenuItem(value: r['id'] as String, child: Text('${r['name']}'))], onChanged: (v) => set(() => role = v!)),
        SwitchListTile(dense: true, value: active, title: const Text('الحساب فعّال'), onChanged: (v) => set(() => active = v)),
        for (final e in allPermissions.entries) CheckboxListTile(dense: true, value: sel.contains(e.key), title: Text(e.value), onChanged: (v) => set(() => v! ? sel.add(e.key) : sel.remove(e.key))),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () { Navigator.pop(ctx); guarded(c, () => repo.setStaffAccess(s['user_id'], role, sel.toList(), tasks.text.trim(), active), reload); }, child: const Text('حفظ'))],
    )));
  }

  void _reset(BuildContext c, Rec s) {
    final pass = TextEditingController();
    var hide = true;
    showDialog(context: c, builder: (_) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
      title: Text('كلمة مرور جديدة لـ ${(s['profiles'] as Map?)?['email'] ?? ''}'),
      content: TextField(controller: pass, obscureText: hide, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(labelText: 'كلمة المرور الجديدة (10 أحرف على الأقل بحروف وأرقام)', suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility : Icons.visibility_off), onPressed: () => set(() => hide = !hide)))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () {
          if (pass.text.length < 10) return;
          final p = pass.text; pass.clear(); Navigator.pop(ctx);
          guarded(c, () async { await repo.resetStaffPassword(s['user_id'], p); if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('تم تغيير كلمة المرور وتسجيل خروج الموظف من كل الأجهزة'))); });
        }, child: const Text('تغيير'))],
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
