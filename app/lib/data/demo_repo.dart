import 'dart:async';
import 'repo.dart';

/// In-memory stand-in used ONLY when no Supabase URL is configured (UI preview
/// and widget tests). It mirrors the permission rules but is NOT the security
/// boundary: the real boundary is Postgres RLS (supabase/migrations).
class DemoRepo implements Repo {
  DemoRepo({String? loginAs}) : _as = loginAs;
  String? _as;
  @override
  bool get isDemo => true;

  static final _roles = <Rec>[
    {'id': 'r1', 'name': 'مدير حسابات', 'permissions': ['customers.view', 'subscriptions.view', 'subscriptions.edit', 'plans.view', 'audit.view']},
    {'id': 'r2', 'name': 'دعم فني', 'permissions': ['customers.view', 'support.view', 'support.edit']},
  ];
  static final _plans = <Rec>[
    {'id': 'p1', 'code': 'basic', 'name': 'أساسي', 'price_egp': 399, 'modules': ['cashier', 'inventory'], 'limits': {'branches': 1, 'users': 3}, 'provisional': true, 'active': true},
    {'id': 'p2', 'code': 'operations', 'name': 'تشغيل', 'price_egp': 799, 'modules': ['cashier', 'inventory', 'recipes', 'purchasing', 'stocktake'], 'limits': {'branches': 1, 'items': 5000}, 'provisional': true, 'active': true},
    {'id': 'p3', 'code': 'business', 'name': 'أعمال', 'price_egp': 1299, 'modules': ['cashier', 'inventory', 'payroll'], 'limits': {'branches': 3, 'employees': 25}, 'provisional': true, 'active': true},
  ];
  final _tenants = <Rec>[
    _t('t1', 'كافيه الندى', 'active', 'p2', 'active'),
    _t('t2', 'مطعم السلطان', 'active', 'p1', 'trial'),
    _t('t3', 'بيتزا الحارة', 'suspended', 'p1', 'past_due'),
    _t('t4', 'مخبز الأمل', 'active', 'p3', 'active'),
  ];
  static Rec _t(String id, String n, String st, String p, String ss) {
    final pl = _plans.firstWhere((x) => x['id'] == p);
    return {'id': id, 'name': n, 'status': st, 'created_at': '2026-11-2${id.substring(1)}', 'plan_id': p, 'plan_name': pl['name'], 'price_egp': pl['price_egp'], 'sub_status': ss, 'period_end': '2026-12-10'};
  }
  final _staff = <Rec>[
    {'user_id': 'u0', 'is_owner': true, 'active': true, 'role_id': null, 'profiles': {'email': 'owner@example.com', 'full_name': 'المالك'}, 'platform_roles': null},
    {'user_id': 'u1', 'is_owner': false, 'active': true, 'role_id': 'r1', 'profiles': {'email': 'mona@example.com', 'full_name': 'منى'}, 'platform_roles': {'name': 'مدير حسابات'}},
    {'user_id': 'u2', 'is_owner': false, 'active': true, 'role_id': 'r2', 'profiles': {'email': 'omar@example.com', 'full_name': 'عمر'}, 'platform_roles': {'name': 'دعم فني'}},
  ];
  final _audit = <Rec>[
    {'id': 3, 'at': '2026-11-25T15:40:00', 'actor_email': 'owner@example.com', 'action': 'UPDATE', 'table_name': 'tenants', 'row_id': 't3'},
    {'id': 2, 'at': '2026-11-25T14:10:00', 'actor_email': 'mona@example.com', 'action': 'UPDATE', 'table_name': 'subscriptions', 'row_id': 't1'},
    {'id': 1, 'at': '2026-11-25T12:00:00', 'actor_email': 'owner@example.com', 'action': 'INSERT', 'table_name': 'platform_roles', 'row_id': 'r2'},
  ];
  final _tickets = <Rec>[
    {'id': 'k1', 'subject': 'مش قادر أضيف صنف', 'body': '', 'status': 'open', 'created_at': '2026-11-25', 'tenants': {'name': 'كافيه الندى'}},
    {'id': 'k2', 'subject': 'تغيير الباقة', 'body': '', 'status': 'pending', 'created_at': '2026-11-24', 'tenants': {'name': 'مطعم السلطان'}},
  ];
  final _items = <Rec>[
    {'id': 'i1', 'name': 'لبن', 'qty': 12, 'unit': 'لتر'},
    {'id': 'i2', 'name': 'سكر', 'qty': 40, 'unit': 'كجم'},
  ];

  Me _me(String email) {
    final isOwner = email.startsWith('owner');
    final s = _staff.where((x) => (x['profiles'] as Map)['email'] == email).toList();
    if (s.isEmpty) return Me('c', email, false, false, {});
    final role = _roles.where((r) => r['id'] == s.first['role_id']);
    return Me(s.first['user_id'], email, isOwner, true,
        role.isEmpty ? {} : (role.first['permissions'] as List).cast<String>().toSet());
  }

  Me get _cur => _me(_as ?? '');
  void _need(String p) {
    if (!_cur.can(p)) throw 'غير مسموح لك بهذا الإجراء';
  }

  void _log(String act, String tbl, String id) => _audit.insert(0, {'id': _audit.length + 1, 'at': DateTime.now().toIso8601String(), 'actor_email': _as, 'action': act, 'table_name': tbl, 'row_id': id});

  @override
  Future<Me?> currentUser() async => _as == null ? null : _cur;
  @override
  Future<void> signIn(String email, String password) async => _as = email;
  @override
  Future<void> signUp(String email, String password, String name) async => _as = email;
  @override
  Future<void> signOut() async => _as = null;
  @override
  Future<bool> claimOwner() async => false;
  @override
  Future<bool> claimInvite() async => false;

  @override
  Future<Rec> stats() async => {
        'tenants': _tenants.length,
        'active': _tenants.where((x) => x['status'] == 'active').length,
        'suspended': _tenants.where((x) => x['status'] == 'suspended').length,
        'trial': _tenants.where((x) => x['sub_status'] == 'trial').length,
        'paying': _tenants.where((x) => x['sub_status'] == 'active').length,
        'mrr': _tenants.where((x) => x['sub_status'] == 'active').fold<num>(0, (a, x) => a + x['price_egp']),
        'open_tickets': _tickets.where((x) => x['status'] == 'open').length,
      };
  @override
  Future<List<Rec>> tenants() async {
    _need('customers.view');
    return List.of(_tenants);
  }

  @override
  Future<void> setTenantStatus(String id, String status) async {
    _need('customers.edit');
    _tenants.firstWhere((x) => x['id'] == id)['status'] = status;
    _log('UPDATE', 'tenants', id);
  }

  @override
  Future<List<Rec>> plans() async => List.of(_plans);
  @override
  Future<void> savePlan(Rec p) async {
    _need('plans.edit');
    if (p['id'] == null) {
      _plans.add({'id': p['code'], 'name': p['name'], 'price_egp': p['price_egp'], 'limits': p['limits'], 'modules': p['modules'], 'active': p['active']});
      _log('INSERT', 'plans', '${p['code']}');
    } else {
      final i = _plans.indexWhere((x) => x['id'] == p['id']);
      _plans[i] = {..._plans[i], 'name': p['name'], 'price_egp': p['price_egp'], 'limits': p['limits'], 'modules': p['modules'], 'active': p['active']};
      _log('UPDATE', 'plans', '${p['id']}');
    }
  }

  @override
  Future<void> setSubscription(String t, String plan, String status) async {
    _need('subscriptions.edit');
    final x = _tenants.firstWhere((x) => x['id'] == t);
    final pl = _plans.firstWhere((p) => p['id'] == plan);
    x..['plan_id'] = plan..['plan_name'] = pl['name']..['price_egp'] = pl['price_egp']..['sub_status'] = status;
    _log('UPDATE', 'subscriptions', t);
  }

  @override
  Future<List<Rec>> roles() async => List.of(_roles);
  @override
  Future<void> saveRole(String? id, String name, List<String> perms) async {
    if (!_cur.isOwner) throw 'للمالك فقط';
    if (id == null) {
      _roles.add({'id': 'r${_roles.length + 1}', 'name': name, 'permissions': perms});
    } else {
      _roles.firstWhere((r) => r['id'] == id)..['name'] = name..['permissions'] = perms;
    }
    _log('UPDATE', 'platform_roles', id ?? 'new');
  }

  @override
  Future<List<Rec>> staff() async => List.of(_staff);
  @override
  Future<List<Rec>> invites() async => [];
  @override
  Future<void> inviteStaff(String email, String roleId) async {
    if (!_cur.isOwner) throw 'للمالك فقط';
    final r = _roles.firstWhere((x) => x['id'] == roleId);
    _staff.add({'user_id': 'u${_staff.length}', 'is_owner': false, 'active': true, 'role_id': roleId, 'profiles': {'email': email, 'full_name': ''}, 'platform_roles': {'name': r['name']}});
    _log('INSERT', 'platform_staff', email);
  }

  @override
  Future<void> createStaff(String email, String password, String name, String roleId, List<String> perms, String tasks) async {
    if (!_cur.isOwner) throw 'للمالك فقط';
    final r = _roles.firstWhere((x) => x['id'] == roleId);
    _staff.add({'user_id': 'u${_staff.length}', 'is_owner': false, 'active': true, 'role_id': roleId, 'permissions': perms, 'tasks': tasks, 'profiles': {'email': email, 'full_name': name}, 'platform_roles': {'name': r['name']}});
    _log('INSERT', 'platform_staff', email);
  }
  @override
  Future<void> resetStaffPassword(String userId, String password) async {
    if (!_cur.isOwner) throw 'للمالك فقط';
    _log('UPDATE', 'platform_staff', userId);
  }
  @override
  Future<void> setStaffAccess(String userId, String roleId, List<String> perms, String tasks, bool active) async {
    if (!_cur.isOwner) throw 'للمالك فقط';
    final m = _staff.firstWhere((x) => x['user_id'] == userId);
    m['role_id'] = roleId; m['permissions'] = perms; m['tasks'] = tasks; m['active'] = active;
    _log('UPDATE', 'platform_staff', userId);
  }
  @override
  Future<void> setStaffActive(String userId, String roleId, bool active) async {
    if (!_cur.isOwner) throw 'للمالك فقط';
    _staff.firstWhere((x) => x['user_id'] == userId)['active'] = active;
    _log('UPDATE', 'platform_staff', userId);
  }

  @override
  Future<List<Rec>> audit() async {
    _need('audit.view');
    return List.of(_audit);
  }

  @override
  Future<List<Rec>> tickets() async {
    _need('support.view');
    return List.of(_tickets);
  }

  @override
  Future<void> setTicketStatus(String id, String status) async {
    _need('support.edit');
    _tickets.firstWhere((x) => x['id'] == id)['status'] = status;
  }

  final _accounts = <Rec>[
    {'id': 'a1', 'email': 'new.cafe@example.com', 'full_name': 'ياسر', 'status': 'pending', 'created_at': '2026-11-25T16:00:00'},
    {'id': 'a2', 'email': 'nada@example.com', 'full_name': 'ندى', 'status': 'approved', 'created_at': '2026-11-20T10:00:00'},
  ];
  final _read = <String>{};
  final _bus = StreamController<void>.broadcast();
  @override
  Future<List<Rec>> supportAgents() async => [
        {'user_id': 'u2', 'name': 'عمر'},
        {'user_id': 'u0', 'name': 'المالك'},
      ];
  @override
  Future<void> assignTicket(String ticketId, String? userId) async {
    _need('support.edit');
    _tickets.firstWhere((x) => x['id'] == ticketId)['assigned_to'] = userId;
    _log('UPDATE', 'support_tickets', ticketId);
    _bus.add(null);
  }

  @override
  Future<Rec> reportSummary() async {
    _need('reports.view');
    return {
      'tenants_by_status': {'active': 3, 'suspended': 1},
      'subs_by_status': {'active': 2, 'trial': 1, 'past_due': 1},
      'tenants_by_plan': {'أساسي': 2, 'تشغيل': 1, 'أعمال': 1},
      'mrr_provisional_egp': 2098,
      'tickets_by_status': {'open': 1, 'pending': 1},
      'open_unassigned_tickets': 2,
      'accounts_by_status': {'approved': 1, 'pending': 1},
      'signups_by_month': {'2026-11': 2},
    };
  }

  @override
  Future<List<Rec>> accounts() async {
    _need('customers.view');
    return List.of(_accounts);
  }

  @override
  Future<void> decideAccount(String userId, String status) async {
    _need('customers.edit');
    _accounts.firstWhere((x) => x['id'] == userId)['status'] = status;
    _log('UPDATE', 'profiles', userId);
    _bus.add(null);
  }

  @override
  Future<Map<String, int>> ticketUnread() async => {
        for (final t in _tickets)
          if (!_read.contains(t['id'])) t['id'] as String: _msgs.where((m) => m['ticket'] == t['id'] && m['from_staff'] == false).length,
      }..removeWhere((_, v) => v == 0);
  @override
  Future<void> markTicketRead(String ticketId) async => _read.add(ticketId);
  @override
  Stream<void> changes(List<String> tables) => _bus.stream;

  @override
  Future<List<Rec>> myTenants() async => [
        {'role': 'owner', 'tenants': {'id': 't1', 'name': 'كافيه الندى', 'status': 'active', 'tenant_modules': [{'module_code': 'cashier', 'enabled': true}, {'module_code': 'inventory', 'enabled': true}], 'subscriptions': {'status': 'active', 'current_period_end': '2026-12-10', 'plans': {'name': 'تشغيل'}}}}
      ];
  @override
  Future<String> createTenant(String name, String planCode) async => 't1';
  // ---- daily flow (in-memory; mirrors the server rules in migration 0009)
  final _menu = <Rec>[
    {'id': 'm1', 'name': 'لاتيه', 'price': 45.5, 'active': true},
    {'id': 'm2', 'name': 'كرواسون', 'price': 30, 'active': true},
    {'id': 'm3', 'name': 'شاي', 'price': 15, 'active': true},
    {'id': 'm4', 'name': 'عصير برتقال', 'price': 40, 'active': true},
    {'id': 'm5', 'name': 'ساندوتش جبنة', 'price': 55, 'active': false},
  ];
  final _orders = <Rec>[];

  @override
  Future<List<Rec>> menu(String t) async => List.of(_menu);

  @override
  Future<void> saveMenuItem(String t, String? id, String name, num price, bool active) async {
    if (price < 0 || price > 100000) throw 'السعر غير صالح';
    if (_menu.any((m) => m['name'] == name && m['id'] != id)) throw 'الصنف ده موجود بالاسم نفسه';
    if (id == null) {
      _menu.add({'id': 'm${_menu.length + 1}', 'name': name, 'price': price, 'active': active});
    } else {
      final i = _menu.indexWhere((m) => m['id'] == id);
      _menu[i] = {..._menu[i], 'name': name, 'price': price, 'active': active};
    }
  }

  @override
  Future<List<Rec>> openOrders(String t) async => _orders.where((o) {
        final s = o['status'];
        return s == 'new' || s == 'preparing' || s == 'ready' || (s == 'served' && o['paid_at'] == null);
      }).toList();

  @override
  Future<Rec> createOrder(String t, String? table, String? note, List<Map<String, dynamic>> lines, String key) async {
    final again = _orders.where((o) => o['client_key'] == key).toList();
    if (again.isNotEmpty) return {'id': again.first['id'], 'number': again.first['number'], 'total': again.first['total']};
    if (lines.isEmpty || lines.length > 50) throw 'تعذر تنفيذ العملية';
    final items = <Rec>[];
    num total = 0;
    for (final l in lines) {
      final m = _menu.where((x) => x['id'] == l['menu_item_id'] && x['active'] == true).toList();
      final q = l['qty'];
      if (m.isEmpty || q is! int || q < 1 || q > 99) throw 'صنف في الطلب اتوقف أو اتحذف، راجع القائمة';
      items.add({'name': m.first['name'], 'qty': q, 'unit_price': m.first['price']});
      total += (m.first['price'] as num) * q;
    }
    final number = _orders.isEmpty ? 1 : (_orders.map((o) => o['number'] as int).reduce((a, b) => a > b ? a : b) + 1);
    final o = {'id': 'o$number', 'number': number, 'status': 'new', 'table_label': (table ?? '').trim().isEmpty ? null : table!.trim(),
      'note': (note ?? '').trim().isEmpty ? null : note!.trim(), 'total': total, 'client_key': key, 'paid_at': null, 'payment_method': null,
      'created_at': DateTime.now().toIso8601String(), 'order_items': items};
    _orders.add(o);
    _bus.add(null);
    return {'id': o['id'], 'number': number, 'total': total};
  }

  Rec _order(String id) => _orders.firstWhere((o) => o['id'] == id);

  @override
  Future<void> setOrderStatus(String id, String status) async {
    final o = _order(id);
    final from = o['status'];
    if (from == status) return;
    if (status == 'cancelled') {
      if (o['paid_at'] != null) throw 'الطلب المدفوع مينفعش يتلغي';
      if (!const ['new', 'preparing', 'ready'].contains(from)) throw 'الطلب اتسلّم أو اتلغى قبل كده';
    } else {
      const prev = {'preparing': 'new', 'ready': 'preparing', 'served': 'ready'};
      if (prev[status] != from) throw 'حالة الطلب اتغيرت، حدّث الشاشة';
    }
    o['status'] = status;
    if (status == 'cancelled') o['cancelled_at'] = DateTime.now().toIso8601String();
    _bus.add(null);
  }

  @override
  Future<void> payOrder(String id, String method) async {
    final o = _order(id);
    if (!const ['cash', 'card'].contains(method)) throw 'تعذر تنفيذ العملية';
    if (o['status'] == 'cancelled') throw 'الطلب ملغي';
    if (o['paid_at'] != null) {
      if (o['payment_method'] == method) return;
      throw 'الطلب ده اتسجل له تحصيل بطريقة تانية';
    }
    o['payment_method'] = method;
    o['paid_at'] = DateTime.now().toIso8601String();
    _bus.add(null);
  }

  @override
  Future<Rec> dailyReport(String t, DateTime? day) async {
    final d = day ?? DateTime.now();
    bool same(String? iso) {
      if (iso == null) return false;
      final x = DateTime.parse(iso);
      return x.year == d.year && x.month == d.month && x.day == d.day;
    }
    final paid = _orders.where((o) => same(o['paid_at'] as String?)).toList();
    num sum(Iterable<Rec> l) => l.fold<num>(0, (a, o) => a + (o['total'] as num));
    final unpaid = _orders.where((o) => o['status'] != 'cancelled' && o['paid_at'] == null);
    final qty = <String, int>{};
    for (final o in paid) {
      for (final i in o['order_items'] as List) { qty[i['name'] as String] = (qty[i['name']] ?? 0) + (i['qty'] as int); }
    }
    final top = qty.entries.toList()..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    return {
      'day': '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
      'paid_count': paid.length, 'revenue': sum(paid),
      'cash': sum(paid.where((o) => o['payment_method'] == 'cash')), 'card': sum(paid.where((o) => o['payment_method'] == 'card')),
      'cancelled_count': _orders.where((o) => o['status'] == 'cancelled' && same(o['cancelled_at'] as String?)).length,
      'open_count': _orders.where((o) => const ['new', 'preparing', 'ready'].contains(o['status'])).length,
      'unpaid_count': unpaid.length, 'unpaid_total': sum(unpaid),
      'top_items': [for (final e in top.take(5)) {'name': e.key, 'qty': e.value}],
    };
  }

  @override
  Future<List<Rec>> items(String t) async => List.of(_items);
  @override
  Future<void> addItem(String t, String name, num qty) async =>
      _items.add({'id': 'i${_items.length + 1}', 'name': name, 'qty': qty, 'unit': 'وحدة'});
  @override
  Future<void> openTicket(String t, String s, String b) async {}

  final _msgs = <Rec>[
    {'ticket': 'k1', 'from_staff': false, 'author_name': 'العميل', 'internal': false, 'body': 'مش قادر أضيف صنف جديد', 'created_at': '2026-11-25T10:00:00'},
    {'ticket': 'k1', 'from_staff': true, 'internal': true, 'body': 'ملاحظة داخلية: العميل تجاوز حد الأصناف في الباقة', 'created_at': '2026-11-25T10:05:00'},
    {'ticket': 'k1', 'from_staff': true, 'author_name': 'عمر', 'internal': false, 'body': 'أهلاً، نراجع الموضوع الآن', 'created_at': '2026-11-25T10:10:00'},
  ];
  @override
  Future<List<Rec>> tenantTickets(String t) async => _tickets.where((x) => (x['tenants'] as Map)['name'] == 'كافيه الندى').toList();
  @override
  Future<List<Rec>> ticketMessages(String id) async => _msgs.where((m) => m['ticket'] == id && (!(m['internal'] as bool) || _cur.can('support.view'))).toList();
  @override
  Future<void> addTicketMessage(String id, String body, {required bool fromStaff, bool internal = false}) async {
    if (fromStaff) _need('support.edit');
    _msgs.add({'ticket': id, 'from_staff': fromStaff, 'author_name': fromStaff ? (_as ?? '').split('@').first : 'العميل', 'internal': internal, 'body': body, 'created_at': DateTime.now().toIso8601String()});
    _log('INSERT', 'ticket_messages', id);
    _read.remove(id);
    _bus.add(null);
  }
}
