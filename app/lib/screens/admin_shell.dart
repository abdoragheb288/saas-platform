import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import 'common.dart';
import 'admin_pages.dart';
import 'team_page.dart';

class _Sec {
  final String title;
  final IconData icon;
  final bool Function(Me) show;
  final Widget Function(Repo, Me) page;
  _Sec(this.title, this.icon, this.show, this.page);
}

class AdminShell extends StatefulWidget {
  const AdminShell({super.key, required this.repo, required this.me, required this.onSignOut, required this.onTenantView});
  final Repo repo;
  final Me me;
  final VoidCallback onSignOut, onTenantView;
  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int idx = const int.fromEnvironment('START_PAGE', defaultValue: 0);
  int unreadTotal = 0, pendingAccounts = 0;
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _counts();
    _sub = widget.repo.changes(['ticket_messages', 'support_tickets', 'profiles']).listen((_) => _counts());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _counts() async {
    try {
      final u = widget.me.can('support.view') ? (await widget.repo.ticketUnread()).values.fold<int>(0, (a, b) => a + b) : 0;
      final p = widget.me.can('customers.view') ? (await widget.repo.accounts()).where((a) => a['status'] == 'pending').length : 0;
      if (mounted) setState(() { unreadTotal = u; pendingAccounts = p; });
    } catch (_) {}
  }

  int _badge(String title) => title == 'الدعم' ? unreadTotal : (title == 'العملاء' ? pendingAccounts : 0);
  Widget _icon(_Sec s) => _badge(s.title) > 0 ? Badge(label: Text('${_badge(s.title)}'), child: Icon(s.icon)) : Icon(s.icon);
  late final List<_Sec> secs = [
    _Sec('نظرة عامة', Icons.dashboard_outlined, (m) => m.can('customers.view'), (r, m) => OverviewPage(repo: r, me: m)),
    _Sec('العملاء', Icons.storefront_outlined, (m) => m.can('customers.view'), (r, m) => CustomersPage(repo: r, me: m)),
    _Sec('الباقات', Icons.sell_outlined, (m) => m.can('plans.view') || m.can('plans.edit'), (r, m) => PlansPage(repo: r, me: m)),
    _Sec('الدعم', Icons.support_agent_outlined, (m) => m.can('support.view'), (r, m) => TicketsPage(repo: r, me: m)),
    _Sec('التقارير', Icons.bar_chart, (m) => m.can('reports.view'), (r, m) => ReportsPage(repo: r)),
    _Sec('فريق الإدارة', Icons.groups_outlined, (m) => m.isOwner, (r, m) => TeamPage(repo: r)),
    _Sec('سجل العمليات', Icons.history, (m) => m.can('audit.view'), (r, m) => AuditPage(repo: r)),
  ].where((s) => s.show(widget.me)).toList();

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 800;
    final cur = secs.isEmpty ? null : secs[idx.clamp(0, secs.length - 1)];
    final title = Text(widget.me.isOwner ? 'لوحة مالك المنصة' : 'لوحة الإدارة');
    final actions = [
      if (wide) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Center(child: Text(widget.me.email, style: const TextStyle(fontSize: 12)))),
      IconButton(tooltip: 'خروج', onPressed: widget.onSignOut, icon: const Icon(Icons.logout)),
    ];
    final body = cur == null
        ? const Empty('لا توجد صلاحيات معينة لحسابك. تواصل مع المالك.')
        : KeyedSubtree(key: ValueKey(cur.title), child: cur.page(widget.repo, widget.me));
    if (wide) {
      return Scaffold(
        appBar: AppBar(title: title, actions: actions),
        body: Row(children: [
          NavigationRail(
            extended: MediaQuery.of(context).size.width >= 1100,
            selectedIndex: idx.clamp(0, secs.isEmpty ? 0 : secs.length - 1),
            onDestinationSelected: (i) => setState(() => idx = i),
            destinations: [for (final s in secs) NavigationRailDestination(icon: _icon(s), label: Text(s.title))],
            trailing: Expanded(child: Align(alignment: Alignment.bottomCenter, child: Padding(padding: const EdgeInsets.only(bottom: 16), child: TextButton(onPressed: widget.onTenantView, child: const Text('عرض كحساب عميل'))))),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: title, actions: actions),
      drawer: Drawer(child: SafeArea(child: ListView(children: [
        for (var i = 0; i < secs.length; i++)
          ListTile(leading: _icon(secs[i]), title: Text(secs[i].title), selected: i == idx, onTap: () { setState(() => idx = i); Navigator.pop(context); }),
      ]))),
      body: body,
    );
  }
}
