import 'dart:async';
import '../logic/payment.dart';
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
        {'role': 'owner', 'tenants': {'id': 't1', 'name': 'كافيه الندى', 'status': 'active', 'tenant_modules': [{'module_code': 'cashier', 'enabled': true}, {'module_code': 'inventory', 'enabled': true}, {'module_code': 'recipes', 'enabled': true}], 'subscriptions': {'status': 'active', 'current_period_end': '2026-12-10', 'plans': {'name': 'تشغيل'}}}}
      ];
  @override
  Future<String> createTenant(String name, String planCode, {String businessType = 'restaurant'}) async => 't1';
  // ---- daily flow (in-memory; mirrors the server rules in migration 0009)
  final _menu = <Rec>[
    {'id': 'm1', 'name': 'لاتيه', 'price': 45.5, 'active': true, 'category_id': 'c1'},
    {'id': 'm2', 'name': 'كرواسون', 'price': 30, 'active': true, 'category_id': 'c2'},
    {'id': 'm3', 'name': 'شاي', 'price': 15, 'active': true, 'category_id': 'c1'},
    {'id': 'm4', 'name': 'عصير برتقال', 'price': 40, 'active': true, 'category_id': 'c3'},
    {'id': 'm5', 'name': 'ساندوتش جبنة', 'price': 55, 'active': false, 'category_id': 'c2'},
  ];
  final _cats = <Rec>[
    {'id': 'c1', 'name': 'مشروبات ساخنة', 'sort_order': 0},
    {'id': 'c2', 'name': 'مخبوزات', 'sort_order': 0},
    {'id': 'c3', 'name': 'عصائر', 'sort_order': 0},
  ];
  final _mats = <Rec>[
    {'id': 'r1', 'name': 'بن', 'unit': 'g', 'stock': 2000, 'min_stock': 500, 'active': true},
    {'id': 'r2', 'name': 'لبن', 'unit': 'ml', 'stock': 10000, 'min_stock': 2000, 'active': true},
    {'id': 'r3', 'name': 'دقيق', 'unit': 'g', 'stock': 5000, 'min_stock': 1000, 'active': true},
  ];
  final _recipes = <Rec>[
    {'menu_item_id': 'm1', 'raw_material_id': 'r1', 'qty': 18},
    {'menu_item_id': 'm1', 'raw_material_id': 'r2', 'qty': 200},
    {'menu_item_id': 'm2', 'raw_material_id': 'r3', 'qty': 80},
  ];
  final _costs = <String, num>{'r1': 0.6, 'r2': 0.04, 'r3': 0.02};
  final _purchases = <Rec>[];
  final _orderCosts = <String, Rec>{};
  final _moves = <Rec>[];
  void _move(String mat, num delta, String reason, [String? orderId, String? note]) {
    final i = _mats.indexWhere((m) => m['id'] == mat);
    _mats[i] = {..._mats[i], 'stock': (_mats[i]['stock'] as num) + delta};
    _moves.insert(0, {'id': _moves.length + 1, 'raw_material_id': mat, 'delta': delta, 'reason': reason, 'note': note, 'order_id': orderId, 'created_at': DateTime.now().toIso8601String()});
  }
  final _orders = <Rec>[];

  @override
  Future<List<Rec>> menu(String t) async => List.of(_menu);

  @override
  Future<String> saveMenuItem(String t, String? id, String name, num price, bool active, {String? categoryId, String? barcode, String? brandName}) async {
    if (price < 0 || price > 100000) throw 'السعر غير صالح';
    if (_menu.any((m) => m['name'] == name && m['id'] != id)) throw 'الصنف ده موجود بالاسم نفسه';
    if (categoryId != null && !_cats.any((c) => c['id'] == categoryId)) throw 'تعذر حفظ الصنف';
    final bc = (barcode ?? '').trim().isEmpty ? null : barcode!.trim();
    if (bc != null && _menu.any((m) => m['barcode'] == bc && m['id'] != id)) throw 'الباركود ده مستخدم لصنف تاني';
    final bn = (brandName ?? '').trim();
    String? brandId;
    if (bn.isNotEmpty) {
      var b = _brands.where((x) => x['name'] == bn).toList();
      if (b.isEmpty) { _brands.add({'id': 'b${_brands.length + 1}', 'name': bn}); b = [_brands.last]; }
      brandId = b.first['id'] as String;
    }
    if (id == null) {
      final nid = 'm${_menu.length + 1}';
      _menu.add({'id': nid, 'name': name, 'price': price, 'active': active, 'category_id': categoryId, 'barcode': bc, 'brand_id': brandId});
      return nid;
    }
    final i = _menu.indexWhere((m) => m['id'] == id);
    _menu[i] = {..._menu[i], 'name': name, 'price': price, 'active': active, 'category_id': categoryId, 'barcode': bc, 'brand_id': brandId};
    return id;
  }

  @override
  Future<List<Rec>> categories(String t) async => List.of(_cats);

  @override
  Future<String> saveCategory(String t, String? id, String name) async {
    if (name.trim().isEmpty) throw 'تعذر حفظ التصنيف';
    if (_cats.any((c) => c['name'] == name && c['id'] != id)) throw 'التصنيف ده موجود بالاسم نفسه';
    if (id == null) {
      final nid = 'c${_cats.length + 1}';
      _cats.add({'id': nid, 'name': name, 'sort_order': 0});
      return nid;
    }
    final i = _cats.indexWhere((c) => c['id'] == id);
    _cats[i] = {..._cats[i], 'name': name};
    return id;
  }

  @override
  Future<void> deleteCategory(String id) async {
    _cats.removeWhere((c) => c['id'] == id);
    for (var i = 0; i < _menu.length; i++) {
      if (_menu[i]['category_id'] == id) _menu[i] = {..._menu[i], 'category_id': null};
    }
  }

  @override
  Future<List<Rec>> materials(String t) async => List.of(_mats);

  @override
  Future<String> saveMaterial(String t, String? id, String name, String unit, num minStock, bool active) async {
    if (!const ['g', 'ml', 'piece'].contains(unit) || minStock < 0) throw 'تعذر حفظ المادة الخام';
    if (_mats.any((m) => m['name'] == name && m['id'] != id)) throw 'المادة دي موجودة بالاسم نفسه';
    if (id == null) {
      final nid = 'r${_mats.length + 1}';
      _mats.add({'id': nid, 'name': name, 'unit': unit, 'stock': 0, 'min_stock': minStock, 'active': active});
      return nid;
    }
    final i = _mats.indexWhere((m) => m['id'] == id);
    _mats[i] = {..._mats[i], 'name': name, 'min_stock': minStock, 'active': active};
    return id;
  }

  @override
  Future<num> adjustStock(String id, num delta, String reason, String? note) async {
    if (delta == 0 || !const ['initial', 'purchase', 'adjust'].contains(reason) || (reason != 'adjust' && delta < 0)) throw 'الكمية غير صالحة';
    _move(id, delta, reason, null, note);
    _bus.add(null);
    return _mats.firstWhere((m) => m['id'] == id)['stock'] as num;
  }

  @override
  Future<List<Rec>> recipes(String t) async => List.of(_recipes);

  @override
  Future<void> setRecipe(String id, List<Map<String, dynamic>> lines) async {
    final seen = <String>{};
    for (final l in lines) {
      final q = l['qty'];
      if (q is! num || q <= 0 || !_mats.any((m) => m['id'] == l['raw_material_id'])) throw 'الوصفة غير صالحة، راجع المكونات والكميات';
      if (!seen.add(l['raw_material_id'] as String)) throw 'المكوّن مكرر في الوصفة';
    }
    _recipes.removeWhere((r) => r['menu_item_id'] == id);
    for (final l in lines) {
      _recipes.add({'menu_item_id': id, 'raw_material_id': l['raw_material_id'], 'qty': l['qty']});
    }
  }

  @override
  Future<List<Rec>> stockMovements(String id) async => _moves.where((m) => m['raw_material_id'] == id).take(30).toList();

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
      var nm = m.first['name'], up = m.first['price'] as num;
      final vid = l['variant_id'];
      if (vid != null) {
        final v = _variants.where((x) => x['id'] == vid && x['menu_item_id'] == m.first['id'] && x['active'] == true).toList();
        if (v.isEmpty) throw 'صنف في الطلب اتوقف أو اتحذف، راجع القائمة';
        nm = '${m.first['name']} - ${v.first['name']}'; up = v.first['price'] as num;
      }
      num msum = 0;
      final mids = (l['modifier_ids'] as List?)?.cast<String>() ?? const <String>[];
      if (mids.length > 8 || mids.toSet().length != mids.length) throw 'تعذر تنفيذ العملية';
      for (final mid in mids) {
        final md = _mods.where((x) => x['id'] == mid && x['active'] == true).toList();
        if (md.isEmpty) throw 'إضافة في الطلب اتوقفت أو اتحذفت، راجع القائمة';
        nm = '$nm + ${md.first['name']}'; up = up + (md.first['price'] as num); msum += md.first['price'] as num;
      }
      items.add({'id': 'i${_orders.length + 1}_${items.length}', 'course': 1, 'menu_item_id': m.first['id'], 'name': nm, 'qty': q, 'unit_price': up, 'variant_id': vid, 'mod_sum': msum});
      total += up * q;
    }
    final number = _orders.isEmpty ? 1 : (_orders.map((o) => o['number'] as int).reduce((a, b) => a > b ? a : b) + 1);
    final o = {'id': 'o$number', 'number': number, 'status': 'new', 'table_label': (table ?? '').trim().isEmpty ? null : table!.trim(),
      'note': (note ?? '').trim().isEmpty ? null : note!.trim(), 'total': total, 'client_key': key, 'paid_at': null, 'payment_method': null,
      'created_at': DateTime.now().toIso8601String(), 'order_items': items, 'fired_courses': 1};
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
    if (status == 'preparing') {
      final use = <String, num>{};
      for (final i in (o['order_items'] as List)) {
        for (final r in _recipes.where((r) => r['menu_item_id'] == i['menu_item_id'])) {
          use[r['raw_material_id'] as String] = (use[r['raw_material_id']] ?? 0) + (r['qty'] as num) * (i['qty'] as int);
        }
      }
      for (final e in use.entries) {
        final m = _mats.firstWhere((x) => x['id'] == e.key);
        if ((m['stock'] as num) < e.value) throw 'مخزون «${m['name']}» مش كفاية لبدء التحضير. زوّد الرصيد من المواد الخام الأول';
      }
      var ct = 0.0, ok = true;
      use.forEach((m, d) { final c = _costs[m]; if (c == null) { ok = false; } else { ct += c * d; } });
      for (final i in (o['order_items'] as List)) { if (!_recipes.any((r) => r['menu_item_id'] == i['menu_item_id'])) ok = false; }
      _orderCosts[id] = {'cost_total': ct, 'complete': ok, 'reversed': 0.0};
      use.forEach((m, d) => _move(m, -d, 'sale', id));
    }
    o['status'] = status;
    if (status == 'cancelled') {
      o['cancelled_at'] = DateTime.now().toIso8601String();
    }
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

  num _cap = 10;
  num _taxRate = 0;
  bool _taxIncl = true;
  Rec? _shift;
  num _cashIn = 0;

  @override
  Future<Rec> applyDiscount(String id, String kind, num value, String reason) async {
    final o = _order(id);
    if (o['paid_at'] != null) throw 'الطلب ده اتسجل له تحصيل';
    if (value < 0 || (kind == 'percent' && value > 100)) throw 'قيمة الخصم غير صالحة';
    if (value > 0 && reason.trim().isEmpty) throw 'اكتب سبب الخصم';
    final total = o['total'] as num;
    final amt = kind == 'percent' ? discountFor(total, value) : value;
    if (amt > total) throw 'قيمة الخصم غير صالحة';
    if (total > 0 && amt * 100 > _cap * total) throw 'الخصم أعلى من الحد المسموح لك. اطلب من المدير';
    o['discount_amount'] = amt;
    o['discount_reason'] = amt == 0 ? null : reason;
    o['due'] = total - amt;
    _bus.add(null);
    return {'discount': amt, 'payable': total - amt};
  }

  @override
  Future<void> paySplit(String id, List<Map<String, dynamic>> lines) async {
    final o = _order(id);
    if (o['status'] == 'cancelled') throw 'الطلب ملغي';
    if (o['paid_at'] != null) throw 'الطلب ده اتسجل له تحصيل';
    final due = (o['total'] as num) - ((o['discount_amount'] as num?) ?? 0);
    final sum = lines.fold<num>(0, (a, l) => a + (l['amount'] as num));
    if ((sum - due).abs() > 0.004) throw 'مجموع الدفع مش مطابق للمطلوب';
    for (final l in lines) {
      if (l['method'] == 'cash') _cashIn += l['amount'] as num;
      if (l['method'] == 'credit') {
        final k = l['account_id'] as String?;
        if (k == null) throw 'بيانات الدفع غير صالحة';
        if ((_credit[k] ?? 0) < (l['amount'] as num)) throw 'الرصيد مش كفاية';
        _credit[k] = _credit[k]! - (l['amount'] as num);
      }
    }
    lines.sort((a, b) => (b['amount'] as num).compareTo(a['amount'] as num));
    o['payment_method'] = lines.first['method'];
    o['paid_at'] = DateTime.now().toIso8601String();
    _bus.add(null);
  }

  @override
  Future<Rec> refundOrder(String id, num amount, String method, String reason, bool restock) async {
    final o = _order(id);
    if (o['paid_at'] == null) throw 'الطلب ده لسه متدفعش';
    if (reason.trim().isEmpty) throw 'اكتب سبب المرتجع';
    final due = (o['total'] as num) - ((o['discount_amount'] as num?) ?? 0);
    final done = (o['refunded_total'] as num?) ?? 0;
    if (done + amount > due) throw 'المرتجع أكبر من المبلغ المدفوع';
    if (restock && done + amount != due) throw 'إرجاع المخزون لازم يكون مع مرتجع كامل';
    o['refunded_total'] = done + amount;
    if (restock) {
      final net = <String, num>{};
      for (final m in _moves.where((m) => m['order_id'] == id && (m['reason'] == 'sale' || '${m['note']}'.startsWith('exchange:')))) {
        net[m['raw_material_id'] as String] = (net[m['raw_material_id']] ?? 0) - (m['delta'] as num);
      }
      net.forEach((mat, q) { if (q > 0) _move(mat, q, 'adjust', id, 'refund:$id'); });
      final oc = _orderCosts[id];
      if (oc != null) oc['reversed'] = oc['cost_total'];
    }
    _bus.add(null);
    return {'refunded_total': done + amount, 'restocked': restock};
  }

  @override
  Future<Rec> reportV2(String t, DateTime? day) async {
    final paid = _orders.where((o) => o['paid_at'] != null).toList();
    num sum(Iterable<Rec> l, String k) => l.fold<num>(0, (a, o) => a + ((o[k] as num?) ?? 0));
    final cash = sum(paid.where((o) => o['payment_method'] == 'cash'), 'total');
    return {'cash_in': cash, 'card_in': sum(paid.where((o) => o['payment_method'] == 'card'), 'total'), 'cash_out': 0, 'card_out': sum(paid, 'refunded_total'), 'refund_count': paid.where((o) => ((o['refunded_total'] as num?) ?? 0) > 0).length, 'discounts': sum(paid, 'discount_amount'), 'tax': 0};
  }

  @override
  Future<List<Rec>> paidOrders(String t) async => [
        for (final o in _orders.reversed.where((o) => o['paid_at'] != null))
          {...o, 'due': (o['total'] as num) - ((o['discount_amount'] as num?) ?? 0)}
      ];

  @override
  Future<Rec> salesSettings(String t) async => {'cashier_discount_cap': _cap, 'tax_rate': _taxRate, 'tax_inclusive': _taxIncl};
  @override
  Future<void> saveSalesSettings(String t, num cap, num taxRate, bool inclusive) async {
    if (cap < 0 || cap > 100 || taxRate < 0 || taxRate > 100) throw 'تعذر حفظ الإعدادات. راجع القيم (٠ إلى ١٠٠)';
    _cap = cap; _taxRate = taxRate; _taxIncl = inclusive;
  }

  @override
  Future<Rec?> currentShift(String t) async => _shift;
  @override
  Future<void> openShift(String t, num openingCash) async {
    _shift ??= {'id': 'shift-1', 'opened_at': DateTime.now().toIso8601String(), 'opening_cash': openingCash};
    _cashIn = 0;
  }
  @override
  Future<Rec> closeShift(String id, num counted, String? note) async {
    final exp = (_shift?['opening_cash'] as num? ?? 0) + _cashIn;
    _shift = null;
    return {'expected': exp, 'counted': counted, 'difference': drawerDifference(exp, counted)};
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
      'costed_count': paid.where((o) => _orderCosts[o['id']]?['complete'] == true).length,
      'uncosted_count': paid.where((o) => _orderCosts[o['id']]?['complete'] != true).length,
      'costed_revenue': paid.where((o) => _orderCosts[o['id']]?['complete'] == true).fold<num>(0, (a, o) => a + ((o['total'] as num) - ((o['refunded_total'] as num?) ?? 0))),
      'cost': paid.where((o) => _orderCosts[o['id']]?['complete'] == true).fold<num>(0, (a, o) => a + (_orderCosts[o['id']]!['cost_total'] as num) - (_orderCosts[o['id']]!['reversed'] as num)),
    };
  }

  @override
  Future<List<Rec>> materialCosts(String t) async => [for (final e in _costs.entries) {'raw_material_id': e.key, 'avg_cost': e.value}];
  @override
  Future<void> setMaterialCost(String id, num? unitCost) async {
    if (unitCost != null && (unitCost < 0 || unitCost > 1000000)) throw 'التكلفة غير صالحة';
    if (unitCost == null) { _costs.remove(id); } else { _costs[id] = unitCost; }
  }
  final _brands = <Rec>[];
  final _variants = <Rec>[];
  final _promos = <Rec>[];
  final _lists = <Rec>[];
  final _listItems = <String, List<Rec>>{};
  @override
  Future<List<Rec>> promotions(String t) async => List.of(_promos);
  @override
  Future<String> savePromotion(String t, String? id, String name, String kind, num value, num minTotal, bool active) async {
    if (_promos.any((p) => p['name'] == name && p['id'] != id)) throw 'في عرض بنفس الاسم';
    final rec = {'id': id ?? 'p${_promos.length + 1}', 'name': name, 'kind': kind, 'value': value, 'min_total': minTotal, 'active': active};
    final i = _promos.indexWhere((p) => p['id'] == id);
    if (i < 0) { _promos.add(rec); } else { _promos[i] = rec; }
    return rec['id'] as String;
  }
  @override
  Future<void> deletePromotion(String id) async => _promos.removeWhere((p) => p['id'] == id);
  @override
  Future<List<Rec>> priceLists(String t) async => List.of(_lists);
  @override
  Future<String> savePriceList(String t, String? id, String name, bool active) async {
    if (_lists.any((p) => p['name'] == name && p['id'] != id)) throw 'في قائمة أسعار بنفس الاسم';
    final rec = {'id': id ?? 'pl${_lists.length + 1}', 'name': name, 'active': active};
    final i = _lists.indexWhere((p) => p['id'] == id);
    if (i < 0) { _lists.add(rec); } else { _lists[i] = rec; }
    return rec['id'] as String;
  }
  @override
  Future<void> deletePriceList(String id) async { _lists.removeWhere((p) => p['id'] == id); _listItems.remove(id); }
  @override
  Future<List<Rec>> priceListItems(String listId) async => List.of(_listItems[listId] ?? const <Rec>[]);
  @override
  Future<void> setPriceListItems(String t, String listId, List<Map<String, dynamic>> rows) async {
    _listItems[listId] = [for (final r in rows) {'menu_item_id': r['menu_item_id'], 'variant_id': r['variant_id'], 'price': r['price']}];
  }
  @override
  Future<Rec> applyPromotion(String orderId, String? promotionId) async {
    final o = _order(orderId);
    if (o['paid_at'] != null) throw 'الطلب ده اتسجل له تحصيل';
    final total = o['total'] as num;
    num amt = 0;
    if (promotionId != null) {
      final p = _promos.where((x) => x['id'] == promotionId && x['active'] == true).toList();
      if (p.isEmpty) throw 'العرض ده مش متاح دلوقتي';
      if (total < (p.first['min_total'] as num)) throw 'قيمة الطلب أقل من الحد الأدنى للعرض';
      final v = p.first['value'] as num;
      amt = p.first['kind'] == 'percent' ? discountFor(total, v) : (v > total ? total : v);
      o['discount_reason'] = 'عرض: ${p.first['name']}';
    } else {
      o['discount_reason'] = null;
    }
    o['discount_amount'] = amt;
    o['due'] = total - amt;
    _bus.add(null);
    return {'discount': amt, 'payable': total - amt};
  }
  @override
  Future<Rec> applyPriceList(String orderId, String? listId) async {
    final o = _order(orderId);
    if (o['paid_at'] != null) throw 'الطلب ده اتسجل له تحصيل';
    if (((o['discount_amount'] as num?) ?? 0) > 0) throw 'شيل الخصم الأول وبعدين غيّر قائمة الأسعار';
    if (listId != null && !_lists.any((l) => l['id'] == listId && l['active'] == true)) throw 'قائمة الأسعار دي مش متاحة';
    num tot = 0;
    for (final i in (o['order_items'] as List)) {
      final its = _listItems[listId] ?? const <Rec>[];
      final hit = its.where((x) => x['menu_item_id'] == i['menu_item_id'] && x['variant_id'] == i['variant_id']).toList();
      final base = _menu.where((m) => m['id'] == i['menu_item_id']).toList();
      final vbase = _variants.where((v) => v['id'] == i['variant_id']).toList();
      final ms = (i['mod_sum'] as num?) ?? 0;
      i['unit_price'] = ((hit.isNotEmpty ? hit.first['price'] : (vbase.isNotEmpty ? vbase.first['price'] : (base.isNotEmpty ? base.first['price'] : (i['unit_price'] as num) - ms))) as num) + ms;
      tot += (i['unit_price'] as num) * (i['qty'] as int);
    }
    o['total'] = tot;
    o['due'] = tot;
    _bus.add(null);
    return {'total': tot, 'payable': tot};
  }
  @override
  Future<List<Rec>> variants(String t) async => List.of(_variants);
  @override
  Future<void> saveVariants(String t, String itemId, List<Map<String, dynamic>> rows) async {
    final names = rows.map((r) => '${r['name']}'.trim()).toList();
    if (names.toSet().length != names.length) throw 'اسم الحجم متكرر في نفس المنتج';
    _variants.removeWhere((v) => v['menu_item_id'] == itemId);
    for (final r in rows) {
      _variants.add({'id': (r['id'] as String?) ?? 'v${_variants.length + 1}_${r['name']}', 'menu_item_id': itemId, 'name': '${r['name']}'.trim(), 'price': r['price'], 'active': true});
    }
  }
  @override
  Future<List<Rec>> brands(String t) async => List.of(_brands);
  final _customers = <Rec>[];
  final _points = <String, int>{};
  final _orderCustomer = <String, String?>{};
  @override
  Future<List<Rec>> customers(String t) async => List.of(_customers);
  @override
  Future<String> saveCustomer(String t, String? id, String name, String? phone, String? note) async {
    final ph = (phone ?? '').trim().isEmpty ? null : phone!.trim();
    if (name.trim().isEmpty) throw 'اكتب الاسم';
    if (ph != null && _customers.any((c) => c['phone'] == ph && c['id'] != id)) throw 'رقم التليفون ده مسجّل لعميل تاني';
    if (id == null) {
      final nid = 'c${_customers.length + 1}';
      _customers.add({'id': nid, 'name': name.trim(), 'phone': ph, 'note': note, 'active': true});
      return nid;
    }
    final i = _customers.indexWhere((c) => c['id'] == id);
    if (i < 0) throw 'العميل مش موجود';
    _customers[i] = {..._customers[i], 'name': name.trim(), 'phone': ph, 'note': note};
    return id;
  }
  @override
  Future<void> setOrderCustomer(String orderId, String? customerId) async => _orderCustomer[orderId] = customerId;
  @override
  Future<Rec> customerSummary(String id) async {
    final n = _orderCustomer.values.where((c) => c == id).length;
    return {'orders': n, 'spent': 0, 'points': _points[id] ?? 0};
  }
  final _features = <String, bool>{};
  @override
  Future<Map<String, bool>> features(String t) async => Map.of(_features);
  @override
  Future<void> setFeature(String t, String code, bool on) async => _features[code] = on;
  final _requests = <Rec>[];
  Rec? _profile;
  @override
  Future<Rec?> tenantProfile(String t) async => _profile;
  @override
  Future<void> saveOnboarding(String t, String city, String phone, int branches, String tax, List<String> names) async =>
      _profile = {'city': city, 'phone': phone, 'branches_count': branches, 'tax_number': tax, 'branch_names': names};
  @override
  Future<List<Rec>> myRequests(String t) async => _requests.where((r) => r['tenant_id'] == t).toList();
  @override
  Future<void> requestUpgrade(String t, String plan, String phone, String note) async {
    if (_requests.any((r) => r['tenant_id'] == t && r['status'] == 'pending')) throw Exception('a request is already pending');
    _requests.add({'id': 'r${_requests.length + 1}', 'kind': 'upgrade', 'tenant_id': t, 'plan_code': plan, 'phone': phone, 'message': note, 'status': 'pending', 'name': 'demo', 'created_at': DateTime.now().toIso8601String()});
  }
  @override
  Future<List<Rec>> subscriptionRequests() async => List.of(_requests);
  @override
  Future<void> decideRequest(String id, bool approve, String note) async {
    final i = _requests.indexWhere((r) => r['id'] == id);
    if (i < 0 || _requests[i]['status'] != 'pending') throw Exception('already decided');
    _requests[i] = {..._requests[i], 'status': approve ? 'approved' : 'rejected', 'decision_note': note};
  }
  final _members = <Rec>[];
  final _invites = <Rec>[];
  @override
  Future<List<String>> myPerms(String t) async => memberPerms.keys.toList();
  @override
  Future<Rec> membersList(String t) async => {
        'members': [{'user_id': 'owner', 'email': 'owner@demo', 'role': 'owner', 'perms': null, 'name': null, 'active': true}, ..._members.map((m) => Map<String, dynamic>.from(m))],
        'invites': _invites.map((m) => Map<String, dynamic>.from(m)).toList(),
      };
  @override
  Future<String> addMember(String t, String email, List<String> perms, String name) async {
    final e = email.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) throw Exception('invalid email');
    _invites.add({'id': 'i${_invites.length + 1}', 'email': e, 'perms': perms, 'name': name});
    return 'invited';
  }
  @override
  Future<void> setMember(String t, String userId, List<String> perms, String name, bool active) async {
    final i = _members.indexWhere((m) => m['user_id'] == userId);
    if (i < 0) throw Exception('member not found');
    _members[i] = {..._members[i], 'perms': perms, 'name': name, 'active': active};
  }
  @override
  Future<void> removeMember(String t, String userId) async => _members.removeWhere((m) => m['user_id'] == userId);
  @override
  Future<void> removeInvite(String t, String id) async => _invites.removeWhere((m) => m['id'] == id);
  @override
  Future<void> createTenantStaff(String t, String email, String password, String name, List<String> perms) async {
    final e = email.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) throw Exception('invalid email');
    if (password.length < 8) throw Exception('كلمة السر لازم 8 حروف على الأقل');
    _members.add({'user_id': 'u${_members.length + 1}', 'email': e, 'role': 'staff', 'perms': perms, 'name': name, 'active': true});
  }
  @override
  Future<void> resetTenantStaffPassword(String t, String userId, String password) async {
    if (password.length < 8) throw Exception('كلمة السر لازم 8 حروف على الأقل');
  }
  @override
  Future<void> deleteTenantStaff(String t, String userId) async => _members.removeWhere((m) => m['user_id'] == userId);
  @override
  Future<int> claimTenantInvites() async => 0;
  @override
  Future<void> applyPreset(String t) async {}
  final _credit = <String, num>{}; // key: customer id or card code
  @override
  Future<Rec> issueCredit(String t, String kind, String? customerId, String? code, String? name, num amount, String method) async {
    if (amount <= 0) throw 'المبلغ غير صالح';
    final k = kind == 'customer' ? customerId! : code!;
    return {'account': k, 'balance': _credit[k] = (_credit[k] ?? 0) + amount};
  }
  @override
  Future<Rec> creditBalance(String t, String? customerId, String? code) async {
    final k = customerId ?? code;
    return _credit.containsKey(k) ? {'account': k, 'balance': _credit[k]} : {'account': null, 'balance': 0};
  }
  @override
  Future<Rec> refundToCredit(String orderId, num amount, String accountId, String reason) async =>
      {'balance': _credit[accountId] = (_credit[accountId] ?? 0) + amount};
  @override
  Future<Rec> reportCredit(String t) async => {'topup_cash': 0, 'topup_card': 0, 'credit_used': 0, 'credit_refunded': 0, 'outstanding': _credit.values.fold<num>(0, (a, b) => a + b)};

  @override
  Future<int> adjustLoyalty(String id, int delta, String reason) async {
    final b = (_points[id] ?? 0) + delta;
    if (delta == 0) throw 'عدد النقاط غير صالح';
    if (b < 0) throw 'رصيد النقاط مش كفاية';
    return _points[id] = b;
  }
  final _suppliers = <Rec>[
    {'id': 's1', 'name': 'مورد الألبان', 'phone': null, 'active': true},
    {'id': 's2', 'name': 'سوق الجملة', 'phone': null, 'active': true},
  ];
  @override
  Future<List<Rec>> suppliers(String t) async => List.of(_suppliers);
  @override
  Future<String> saveSupplier(String t, String name) async {
    if (_suppliers.any((s) => s['name'] == name)) throw 'المورد ده موجود بالاسم نفسه';
    final id = 's${_suppliers.length + 1}';
    _suppliers.add({'id': id, 'name': name, 'phone': null, 'active': true});
    return id;
  }
  @override
  Future<void> linkMaterialProduct(String materialId, String? productId) async {
    final i = _mats.indexWhere((m) => m['id'] == materialId);
    if (i < 0) return;
    if (productId != null && _mats.any((m) => m['id'] != materialId && m['product_id'] == productId)) throw 'المنتج ده مربوط بمادة تانية';
    _mats[i] = {..._mats[i], 'product_id': productId, 'kind': productId == null ? 'ingredient' : 'product'};
  }

  @override
  Future<Rec> receivePurchase(String t, String? supplier, String? note, List<Map<String, dynamic>> lines, String key, {String? supplierId}) async {
    final prior = _purchases.where((p) => p['client_key'] == key);
    if (prior.isNotEmpty) return {'id': prior.first['id'], 'total': prior.first['total'], 'repeat': true};
    if (lines.isEmpty) throw 'أضف صنف واحد على الأقل';
    num tot = 0;
    for (final l in lines) {
      final q = l['qty'], lt = l['line_total'];
      if (q is! num || q <= 0 || lt is! num || lt < 0 || !_mats.any((m) => m['id'] == l['raw_material_id'])) throw 'بيانات المشتريات غير صالحة';
    }
    for (final l in lines) {
      final id = l['raw_material_id'] as String, q = l['qty'] as num, lt = l['line_total'] as num;
      final m = _mats.firstWhere((x) => x['id'] == id);
      final old = _costs[id];
      _costs[id] = (old == null || (m['stock'] as num) <= 0) ? lt / q : ((m['stock'] as num) * old + lt) / ((m['stock'] as num) + q);
      _move(id, q, 'purchase', null, supplier);
      tot += lt;
    }
    final pid = 'p${_purchases.length + 1}';
    _purchases.insert(0, {
      'id': pid, 'supplier': supplier, 'note': note, 'purchased_on': DateTime.now().toIso8601String().substring(0, 10), 'total': tot,
      'created_at': DateTime.now().toIso8601String(), 'client_key': key, 'supplier_id': supplierId,
      'purchase_items': [for (final l in lines) {'raw_material_id': l['raw_material_id'], 'qty': l['qty'], 'line_total': l['line_total']}],
    });
    _bus.add(null);
    return {'id': pid, 'total': tot, 'repeat': false};
  }
  @override
  Future<List<Rec>> purchases(String t) async => List.of(_purchases);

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

  final _pos = <Rec>[];
  final _supPays = <Rec>[];
  final _counts = <String, Map<String, num>>{};
  final _posted = <String>{};

  @override
  Future<num> recordWaste(String id, num qty, String reason) async {
    final m = _mats.firstWhere((x) => x['id'] == id);
    if (qty <= 0 || reason.trim().isEmpty) throw 'بيانات غير صالحة';
    if (qty > (m['stock'] as num)) throw 'الكمية أكبر من الرصيد';
    _move(id, -qty, 'adjust', null, 'waste:${reason.trim()}');
    _bus.add(null);
    return _mats.firstWhere((x) => x['id'] == id)['stock'] as num;
  }

  @override
  Future<List<Rec>> wasteReport(String t) async {
    final by = <String, num>{};
    for (final mv in _moves) {
      if ((mv['note'] as String?)?.startsWith('waste:') ?? false) by[mv['raw_material_id'] as String] = (by[mv['raw_material_id']] ?? 0) - (mv['delta'] as num);
    }
    return [for (final e in by.entries) {
      'raw_material_id': e.key, 'name': _mats.firstWhere((m) => m['id'] == e.key)['name'], 'unit': _mats.firstWhere((m) => m['id'] == e.key)['unit'],
      'qty': e.value, 'cost': (e.value * (_costs[e.key] ?? 0)),
    }];
  }

  @override
  Future<String> startStocktake(String t, String key) async { _counts.putIfAbsent(key, () => {}); return key; }

  @override
  Future<void> setStocktakeCount(String s, String m, num counted) async {
    if (_posted.contains(s)) throw 'الجرد اتسجل قبل كده';
    if (counted < 0) throw 'الكمية غير صالحة';
    _counts.putIfAbsent(s, () => {})[m] = counted;
  }

  @override
  Future<Rec> postStocktake(String s) async {
    if (_posted.contains(s)) return {'posted': true, 'adjusted': 0, 'repeat': true};
    var n = 0;
    for (final e in (_counts[s] ?? {}).entries) {
      final d = e.value - (_mats.firstWhere((m) => m['id'] == e.key)['stock'] as num);
      if (d != 0) { _move(e.key, d, 'adjust', null, 'stocktake:$s'); n++; }
    }
    _posted.add(s);
    _bus.add(null);
    return {'posted': true, 'adjusted': n, 'repeat': false};
  }

  @override
  Future<List<Rec>> purchaseOrders(String t) async => List.of(_pos);

  @override
  Future<String> createPurchaseOrder(String t, String? supplierId, String? note, List<Map<String, dynamic>> lines, String key) async {
    final prior = _pos.where((p) => p['client_key'] == key);
    if (prior.isNotEmpty) return prior.first['id'] as String;
    if (lines.isEmpty) throw 'أضف صنف واحد على الأقل';
    final id = 'po${_pos.length + 1}';
    _pos.insert(0, {'id': id, 'supplier_id': supplierId, 'status': 'ordered', 'note': note, 'created_at': DateTime.now().toIso8601String(), 'client_key': key,
      'purchase_order_items': [for (final l in lines) {'raw_material_id': l['raw_material_id'], 'qty': l['qty'], 'est_total': l['est_total'] ?? 0}]});
    _bus.add(null);
    return id;
  }

  @override
  Future<void> cancelPurchaseOrder(String id) async {
    final i = _pos.indexWhere((p) => p['id'] == id);
    if (_pos[i]['status'] == 'received') throw 'الأمر اتستلم قبل كده';
    _pos[i] = {..._pos[i], 'status': 'cancelled'};
    _bus.add(null);
  }

  @override
  Future<Rec> receivePurchaseOrder(String id, {List<Map<String, dynamic>>? lines}) async {
    final i = _pos.indexWhere((p) => p['id'] == id);
    if (_pos[i]['status'] == 'received') return {'id': _pos[i]['purchase_id'], 'repeat': true};
    if (_pos[i]['status'] == 'cancelled') throw 'الأمر ملغي';
    final ls = lines ?? [for (final l in _pos[i]['purchase_order_items'] as List) {'raw_material_id': l['raw_material_id'], 'qty': l['qty'], 'line_total': l['est_total']}];
    final r = await receivePurchase('t', null, 'PO', ls, id, supplierId: _pos[i]['supplier_id'] as String?);
    _pos[i] = {..._pos[i], 'status': 'received', 'purchase_id': r['id']};
    _bus.add(null);
    return r;
  }

  @override
  Future<void> paySupplier(String t, String supplierId, num amount, String? note, String key) async {
    if (amount <= 0) throw 'المبلغ غير صالح';
    if (_supPays.any((p) => p['client_key'] == key)) return;
    _supPays.add({'supplier_id': supplierId, 'amount': amount, 'client_key': key});
    _bus.add(null);
  }

  @override
  Future<List<Rec>> supplierBalances(String t) async => [
    for (final s in _suppliers) () {
      final bought = _purchases.where((p) => p['supplier_id'] == s['id']).fold<num>(0, (a, p) => a + (p['total'] as num));
      final paid = _supPays.where((p) => p['supplier_id'] == s['id']).fold<num>(0, (a, p) => a + (p['amount'] as num));
      return {'supplier_id': s['id'], 'name': s['name'], 'purchased': bought, 'paid': paid, 'balance': bought - paid};
    }(),
  ];

  final _expenses = <Rec>[];

  @override
  Future<List<Rec>> expenses(String t) async => List.of(_expenses);

  @override
  Future<String> recordExpense(String t, num amount, String category, String? note, String key) async {
    final prior = _expenses.where((e) => e['client_key'] == key);
    if (prior.isNotEmpty) return prior.first['id'] as String;
    if (amount <= 0) throw 'المبلغ غير صالح';
    if (category.trim().isEmpty) throw 'اكتب الفئة';
    final id = 'x${_expenses.length + 1}';
    _expenses.insert(0, {'id': id, 'amount': amount, 'category': category.trim(), 'note': note, 'spent_on': DateTime.now().toIso8601String().substring(0, 10), 'voided_at': null, 'client_key': key});
    _bus.add(null);
    return id;
  }

  @override
  Future<void> voidExpense(String id) async {
    final i = _expenses.indexWhere((e) => e['id'] == id);
    if (i >= 0) _expenses[i] = {..._expenses[i], 'voided_at': DateTime.now().toIso8601String()};
    _bus.add(null);
  }

  @override
  Future<Rec> expenseReport(String t) async {
    final live = _expenses.where((e) => e['voided_at'] == null);
    final by = <String, num>{};
    for (final e in live) { by[e['category'] as String] = (by[e['category']] ?? 0) + (e['amount'] as num); }
    final list = by.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return {'total': live.fold<num>(0, (a, e) => a + (e['amount'] as num)), 'count': live.length, 'by_category': [for (final e in list) {'category': e.key, 'total': e.value}]};
  }

  final _mods = <Rec>[];

  @override
  Future<List<Rec>> modifiers(String t) async => List.of(_mods);

  @override
  Future<void> saveModifier(String t, String? id, String name, num price, bool active) async {
    if (name.trim().isEmpty || price < 0) throw 'تعذر تنفيذ العملية';
    if (id == null) {
      if (_mods.any((m) => m['name'] == name.trim())) throw 'الاسم ده موجود قبل كده';
      _mods.add({'id': 'md${_mods.length + 1}', 'name': name.trim(), 'price': price, 'active': true});
    } else {
      final i = _mods.indexWhere((m) => m['id'] == id);
      if (i >= 0) _mods[i] = {..._mods[i], 'name': name.trim(), 'price': price, 'active': active};
    }
    _bus.add(null);
  }

  @override
  Future<void> deleteModifier(String id) async {
    _mods.removeWhere((m) => m['id'] == id);
    _bus.add(null);
  }

  final _tips = <String, Rec>{};

  @override
  Future<void> recordTip(String orderId, String method, num amount) async {
    final o = _order(orderId);
    if (!const ['cash', 'card'].contains(method) || amount <= 0 || amount > 1000000) throw 'تعذر تنفيذ العملية';
    if (o['paid_at'] == null) throw 'الطلب لسه متحصّلش';
    final ex = _tips[orderId];
    if (ex != null) {
      if (ex['amount'] == amount && ex['method'] == method) return;
      throw 'البقشيش اتسجل قبل كده';
    }
    _tips[orderId] = {'method': method, 'amount': amount};
  }

  @override
  Future<Rec> tipReport(String t) async {
    num sum(String? m) => _tips.values.where((x) => m == null || x['method'] == m).fold<num>(0, (a, x) => a + (x['amount'] as num));
    return {'total': sum(null), 'cash': sum('cash'), 'card': sum('card'), 'count': _tips.length};
  }

  @override
  Future<Rec> payTable(String t, String table, String method) async {
    final lbl = table.trim();
    if (lbl.isEmpty || !const ['cash', 'card'].contains(method)) throw 'تعذر تنفيذ العملية';
    final list = _orders.where((o) => o['table_label'] == lbl && o['paid_at'] == null && o['status'] != 'cancelled').toList();
    if (list.isEmpty) throw 'مفيش طلبات مفتوحة على الطاولة دي';
    num sum = 0;
    for (final o in list) {
      sum += (o['due'] ?? o['total']) as num;
      await payOrder(o['id'] as String, method);
    }
    return {'orders': list.length, 'paid': sum};
  }

  final _bundles = <Rec>[];

  @override
  Future<List<Rec>> bundleComponents(String t) async => _bundles.map((b) => Map<String, dynamic>.from(b)).toList();

  @override
  Future<void> setBundle(String itemId, List<Map<String, dynamic>> components) async {
    if (components.length > 20) throw 'تعذر تنفيذ العملية';
    final seen = <String>{};
    for (final c in components) {
      final id = c['item_id'] as String, q = c['qty'];
      if (id == itemId || !seen.add(id) || q is! num || q <= 0 || !_menu.any((m) => m['id'] == id)) throw 'تعذر تنفيذ العملية';
      if (_bundles.any((b) => b['bundle_item_id'] == id)) throw 'الباقة مينفعش تحتوي باقة تانية';
    }
    if (_bundles.any((b) => b['component_item_id'] == itemId)) throw 'الصنف ده جزء من باقة تانية';
    _bundles.removeWhere((b) => b['bundle_item_id'] == itemId);
    for (final c in components) { _bundles.add({'bundle_item_id': itemId, 'component_item_id': c['item_id'], 'qty': c['qty']}); }
    _bus.add(null);
  }

  final _exReturns = <Rec>[];

  @override
  Future<List<Rec>> orderLines(String orderId) async {
    final o = _order(orderId);
    final items = (o['order_items'] as List).cast<Rec>();
    return [for (var i = 0; i < items.length; i++) {
      'id': '$orderId-$i', 'name': items[i]['name'], 'qty': items[i]['qty'], 'unit_price': items[i]['unit_price'],
      'returned': _exReturns.where((r) => r['order_item_id'] == '$orderId-$i').fold<int>(0, (a, r) => a + (r['qty'] as int)),
    }];
  }

  @override
  Future<Rec> exchangeOrder(String orderId, List<Map<String, dynamic>> returns, List<Map<String, dynamic>> newLines, String method, bool restock, String key) async {
    final again = _orders.where((o) => o['client_key'] == key).toList();
    if (again.isNotEmpty) return {'new_order': again.first['id'], 'repeat': true};
    final o = _order(orderId);
    if (o['paid_at'] == null) throw 'الطلب ده لسه متدفعش';
    if (returns.isEmpty) throw 'تعذر تنفيذ العملية';
    final lines = await orderLines(orderId);
    num sum = 0;
    for (final r in returns) {
      final l = lines.where((x) => x['id'] == r['order_item_id']).toList();
      final q = r['qty'];
      if (l.isEmpty || q is! int || q < 1 || (l.first['returned'] as int) + q > (l.first['qty'] as int)) throw 'المرتجع أكبر من الكمية المباعة';
      sum += (l.first['unit_price'] as num) * q;
    }
    final due = (o['total'] as num) - ((o['discount_amount'] as num?) ?? 0);
    var val = due == 0 ? 0 : (sum * due / (o['total'] as num));
    final left = due - ((o['refunded_total'] as num?) ?? 0);
    if (val > left) val = left;
    String? nid;
    if (newLines.isNotEmpty) {
      final nw = await createOrder('demo', o['table_label'] as String?, 'تبديل عن طلب ${o['number']}', newLines, key);
      nid = nw['id'] as String;
      _order(nid)['exchange_of'] = orderId;
    }
    if (val > 0) o['refunded_total'] = ((o['refunded_total'] as num?) ?? 0) + val;
    final sold = _moves.any((m) => m['order_id'] == orderId && m['reason'] == 'sale');
    for (final r in returns) {
      _exReturns.add({'order_item_id': r['order_item_id'], 'qty': r['qty']});
      if (restock && sold) {
        final item = (o['order_items'] as List)[int.parse('${r['order_item_id']}'.split('-').last)];
        for (final rc in _recipes.where((x) => x['menu_item_id'] == item['menu_item_id'])) {
          final d = (rc['qty'] as num) * (r['qty'] as int);
          final mat = rc['raw_material_id'] as String;
          _move(mat, d, 'adjust', orderId, 'exchange:$orderId');
          final oc = _orderCosts[orderId];
          if (oc != null) {
            final c = _costs[mat] ?? 0;
            oc['reversed'] = ((oc['reversed'] as num) + c * d).clamp(0, oc['cost_total'] as num);
          }
        }
      }
    }
    _bus.add(null);
    return {'new_order': nid, 'refunded': val, 'repeat': false};
  }

  final _pins = <String, String>{};
  int _pinFails = 0;
  final _approvals = <String, Rec>{};

  @override
  Future<void> setMyPin(String t, String pin) async {
    if (!RegExp(r'^[0-9]{4,6}$').hasMatch(pin)) throw 'الرقم السري لازم يكون من 4 لـ 6 أرقام';
    _pins['demo-manager'] = pin;
    _bus.add(null);
  }

  @override
  Future<bool> hasMyPin(String t) async => _pins.containsKey('demo-manager');

  @override
  Future<List<Rec>> listApprovers(String t) async => _pins.isEmpty ? [] : [{'user_id': 'demo-manager', 'label': 'المدير', 'role': 'manager'}];

  @override
  Future<Rec> requestApproval(String orderId, String action, String approverId, String pin) async {
    if (!_pins.containsKey(approverId)) return {'ok': false, 'reason': 'no_pin'};
    if (_pinFails >= 5) return {'ok': false, 'reason': 'locked'};
    if (_pins[approverId] != pin) { _pinFails++; return {'ok': false, 'reason': _pinFails >= 5 ? 'locked' : 'wrong_pin'}; }
    _pinFails = 0;
    final id = 'ap${_approvals.length + 1}';
    _approvals[id] = {'order': orderId, 'action': action, 'used': false};
    return {'ok': true, 'approval': id};
  }

  void _use(String ap, String order, String action) {
    final a = _approvals[ap];
    if (a == null || a['order'] != order || a['action'] != action || a['used'] == true) throw 'الموافقة انتهت أو اتستخدمت. اطلب موافقة جديدة';
    a['used'] = true;
  }

  @override
  Future<Rec> applyDiscountApproved(String id, String kind, num value, String reason, String approval) async {
    final o = _order(id);
    if (o['paid_at'] != null) throw 'الطلب ده اتسجل له تحصيل';
    if (value <= 0 || (kind == 'percent' && value > 100) || reason.trim().isEmpty) throw 'قيمة الخصم غير صالحة';
    final total = o['total'] as num;
    final amt = kind == 'percent' ? discountFor(total, value) : value;
    if (amt > total) throw 'قيمة الخصم غير صالحة';
    _use(approval, id, 'discount');
    o['discount_amount'] = amt;
    o['discount_reason'] = reason;
    o['due'] = total - amt;
    _bus.add(null);
    return {'discount': amt, 'payable': total - amt};
  }

  @override
  Future<Rec> refundOrderApproved(String id, num amount, String method, String reason, bool restock, String approval) async {
    _use(approval, id, 'refund');
    return refundOrder(id, amount, method, reason, restock);
  }

  /// Demo hook: pretend the network is down for the next calls.
  bool offline = false;
  final _short = <Rec>[];

  @override
  Future<Rec> replayOffline(String t, String? table, String? note, List<Map<String, dynamic>> lines, String key, DateTime takenAt) async {
    if (offline) throw kNetworkDown;
    final again = _orders.where((o) => o['client_key'] == key).toList();
    if (again.isNotEmpty) return {'id': again.first['id'], 'number': again.first['number'], 'repeat': true, 'shortfalls': 0};
    final r = await createOrder(t, table, note, lines, key);
    _bus.add(null);
    return {'id': r['id'], 'number': r['number'], 'repeat': false, 'shortfalls': 0};
  }

  @override
  Future<List<Rec>> openShortfalls(String t) async => _short.where((s) => s['resolved'] != true).toList();

  @override
  Future<void> resolveShortfall(String id) async {
    for (final s in _short) { if (s['id'] == id) s['resolved'] = true; }
  }

  final _branches = <Rec>[
    {'id': 'b1', 'name': 'الفرع الرئيسي', 'is_default': true},
  ];
  final _batches = <Rec>[];
  final _siblings = <String, String>{};

  @override
  Future<List<Rec>> branches(String t) async => _branches.map((b) => Map<String, dynamic>.from(b)).toList();

  @override
  Future<String> createBranch(String t, String name) async {
    final n = name.trim();
    if (n.isEmpty || n.length > 60) throw 'اسم غير صالح';
    if (_branches.any((b) => b['name'] == n)) throw 'اسم الفرع مستخدم قبل كده';
    final id = 'b${_branches.length + 1}';
    _branches.add({'id': id, 'name': n, 'is_default': false});
    return id;
  }

  final _transferKeys = <String, Rec>{};

  @override
  Future<Rec> transferStock(String materialId, String toBranchId, num qty, String? note, String key) async {
    final seen = _transferKeys[key];
    if (seen != null) return {...seen, 'repeat': true};
    final m = _mats.firstWhere((x) => x['id'] == materialId);
    if (qty <= 0) throw 'الكمية غير صالحة';
    if (qty > (m['stock'] as num)) throw 'الكمية أكبر من الرصيد الحالي';
    final branch = _branches.firstWhere((b) => b['id'] == toBranchId);
    if ((m['branch_id'] ?? 'b1') == toBranchId) throw 'التحويل لازم يكون لفرع تاني ولنفس وحدة القياس';
    final sibKey = '$materialId|$toBranchId';
    var sib = _siblings[sibKey];
    if (sib == null) {
      sib = 'r${_mats.length + 1}';
      _siblings[sibKey] = sib;
      _mats.add({'id': sib, 'name': '${m['name']} (${branch['name']})', 'unit': m['unit'], 'stock': 0, 'min_stock': 0, 'active': true, 'branch_id': toBranchId});
    }
    _move(materialId, -qty, 'adjust', null, 'transfer');
    _move(sib, qty, 'adjust', null, 'transfer');
    _bus.add(null);
    return _transferKeys[key] = {'id': 'x${_transferKeys.length + 1}', 'repeat': false};
  }

  @override
  Future<String> addBatch(String materialId, num qty, DateTime? expiresOn, String? note) async {
    if (qty <= 0) throw 'الكمية غير صالحة';
    _move(materialId, qty, 'purchase', null, 'batch');
    final id = 'bt${_batches.length + 1}';
    _batches.add({'id': id, 'raw_material_id': materialId, 'qty_remaining': qty, 'expires_on': expiresOn?.toIso8601String().substring(0, 10)});
    _bus.add(null);
    return id;
  }

  @override
  Future<List<Rec>> expiringBatches(String t, int days) async {
    final limit = DateTime.now().add(Duration(days: days));
    final out = <Rec>[];
    for (final b in _batches.where((b) => b['expires_on'] != null && (b['qty_remaining'] as num) > 0)) {
      final d = DateTime.parse('${b['expires_on']}');
      if (d.isAfter(limit)) continue;
      final m = _mats.firstWhere((x) => x['id'] == b['raw_material_id']);
      out.add({'id': b['id'], 'raw_material_id': m['id'], 'material': m['name'], 'unit': m['unit'], 'qty_remaining': b['qty_remaining'], 'expires_on': b['expires_on'], 'expired': d.isBefore(DateTime.now().subtract(const Duration(days: 1)))});
    }
    out.sort((a, b) => '${a['expires_on']}'.compareTo('${b['expires_on']}'));
    return out;
  }

  @override
  Future<num> writeOffBatch(String id) async {
    final i = _batches.indexWhere((b) => b['id'] == id);
    final q = _batches[i]['qty_remaining'] as num;
    if (q <= 0) return 0;
    _batches[i] = {..._batches[i], 'qty_remaining': 0};
    _move('${_batches[i]['raw_material_id']}', -q, 'adjust', null, 'waste:منتهي الصلاحية');
    _bus.add(null);
    return q;
  }

  @override
  Future<void> setItemCourse(String itemId, int course) async {
    if (course < 1 || course > 5) throw 'رقم الدور غير صالح';
    for (final o in _orders) {
      final its = (o['order_items'] as List).cast<Map<String, dynamic>>();
      final k = its.indexWhere((x) => x['id'] == itemId);
      if (k >= 0) {
        if (o['paid_at'] != null || o['status'] == 'served' || o['status'] == 'cancelled') throw 'الطلب اتقفل';
        its[k] = {...its[k], 'course': course};
        _bus.add(null);
        return;
      }
    }
    throw 'تعذر تنفيذ العملية';
  }

  @override
  Future<int> fireNextCourse(String orderId) async {
    final o = _order(orderId);
    final fired = (o['fired_courses'] as int?) ?? 1;
    final later = (o['order_items'] as List).map((x) => (x['course'] as int?) ?? 1).where((c) => c > fired).toList()..sort();
    if (later.isEmpty) return fired;
    o['fired_courses'] = later.first;
    _bus.add(null);
    return later.first;
  }

  final _reservations = <Rec>[];

  @override
  Future<List<Rec>> reservations(String t, DateTime from) async =>
      (_reservations.where((r) => !DateTime.parse('${r['at']}').isBefore(from)).map((r) => Map<String, dynamic>.from(r)).toList()
        ..sort((a, b) => '${a['at']}'.compareTo('${b['at']}')));

  @override
  Future<String> createReservation(String t, String name, String? phone, int party, DateTime at, String? table, String? note) async {
    if (name.trim().isEmpty || party < 1 || party > 50) throw 'بيانات الحجز غير صالحة';
    if (at.isBefore(DateTime.now().subtract(const Duration(days: 1)))) throw 'الميعاد غير صالح';
    final id = 'rs${_reservations.length + 1}';
    _reservations.add({'id': id, 'name': name.trim(), 'phone': phone, 'party': party, 'at': at.toIso8601String(), 'table_label': table, 'note': note, 'status': 'booked'});
    _bus.add(null);
    return id;
  }

  @override
  Future<void> setReservationStatus(String id, String status) async {
    if (!const ['booked', 'seated', 'done', 'cancelled', 'no_show'].contains(status)) throw 'حالة غير صالحة';
    final i = _reservations.indexWhere((r) => r['id'] == id);
    _reservations[i] = {..._reservations[i], 'status': status};
    _bus.add(null);
  }

  @override
  Future<List<Rec>> menuEngineering(String t, DateTime? from, DateTime? to) async {
    final by = <String, Rec>{};
    for (final o in _orders.where((o) => o['paid_at'] != null && o['status'] != 'cancelled')) {
      for (final i in (o['order_items'] as List).cast<Map<String, dynamic>>()) {
        final id = '${i['menu_item_id']}';
        final cur = by[id] ?? {'menu_item_id': id, 'name': i['name'], 'qty': 0, 'revenue': 0.0};
        cur['qty'] = (cur['qty'] as int) + (i['qty'] as int);
        cur['revenue'] = (cur['revenue'] as num) + (i['qty'] as int) * (i['unit_price'] as num);
        by[id] = cur;
      }
    }
    return [for (final r in by.values) {...r, 'unit_cost': 0, 'cost_known': false, 'margin': null}];
  }

  final _seasons = <String, String>{};

  @override
  Future<List<Rec>> seasonReport(String t) async => [
        for (final m in _menu) {'menu_item_id': m['id'], 'name': m['name'], 'season': _seasons['${m['id']}'], 'price': m['price'], 'units': 0, 'revenue': 0, 'last_sale': null, 'slow': true},
      ];

  @override
  Future<void> setItemSeason(String itemId, String? season) async {
    if (season == null || season.trim().isEmpty) {
      _seasons.remove(itemId);
    } else {
      _seasons[itemId] = season.trim();
    }
  }

  @override
  Future<List<Rec>> sizeCurve(String t, String itemId) async => [];

  final _attrs = <String, Map<String, String>>{};

  @override
  Future<Rec> decantBottles(String bottle, String ml, num bottles, num mlPerBottle, String key) async => {'ml': bottles * mlPerBottle, 'cost_per_ml': null, 'repeat': false};

  @override
  Future<List<Rec>> itemAttributes(String t, String itemId) async => [for (final e in (_attrs[itemId] ?? {}).entries) {'key': e.key, 'value': e.value}];

  @override
  Future<void> setItemAttribute(String itemId, String key, String value) async {
    final m = _attrs.putIfAbsent(itemId, () => {});
    if (value.trim().isEmpty) {
      m.remove(key.trim());
    } else {
      m[key.trim()] = value.trim();
    }
  }

  final _held = <String, Rec>{};
  final _deals = <Rec>[];

  @override
  Future<String> holdCart(String t, String label, List<Map<String, dynamic>> lines) async {
    if (label.trim().isEmpty || lines.isEmpty) throw 'السلة فاضية أو الاسم مش مظبوط';
    final id = 'h${_held.length + 1}-${DateTime.now().microsecondsSinceEpoch}';
    _held[id] = {'id': id, 'label': label.trim(), 'created_at': DateTime.now().toIso8601String(), 'lines': lines};
    return id;
  }

  @override
  Future<List<Rec>> heldCarts(String t) async => [for (final h in _held.values) {'id': h['id'], 'label': h['label'], 'created_at': h['created_at']}];

  @override
  Future<List<dynamic>> recallCart(String id) async {
    final h = _held.remove(id);
    if (h == null) throw 'مش مسموح';
    return h['lines'] as List<dynamic>;
  }

  @override
  Future<List<Rec>> supplierDeals(String t) async => List.of(_deals);

  @override
  Future<void> saveSupplierDeal(String? id, String supplierId, String materialId, num price, DateTime? from, DateTime? to, String? note) async {
    if (price <= 0 || (from != null && to != null && to.isBefore(from))) throw 'سعر الاتفاق أو التواريخ مش مظبوطة';
    _deals.removeWhere((d) => d['id'] == id);
    _deals.add({'id': id ?? 'd${_deals.length + 1}', 'supplier_id': supplierId, 'raw_material_id': materialId, 'unit_price': price, 'valid_from': from?.toIso8601String(), 'valid_to': to?.toIso8601String(), 'note': note, 'suppliers': {'name': supplierId}, 'raw_materials': {'name': materialId, 'unit': 'g'}});
  }

  @override
  Future<void> removeSupplierDeal(String id) async => _deals.removeWhere((d) => d['id'] == id);

  @override
  Future<List<Rec>> costChanges(String t) async => [];
}
