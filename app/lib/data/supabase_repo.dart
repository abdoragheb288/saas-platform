import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../logic/payment.dart';
import 'repo.dart';

class SupabaseRepo implements Repo {
  SupabaseClient get _c => Supabase.instance.client;
  @override
  bool get isDemo => false;

  List<Rec> _l(dynamic r) => (r as List).cast<Map<String, dynamic>>();

  @override
  Future<Me?> currentUser() async {
    final u = _c.auth.currentUser;
    if (u == null) return null;
    final s = await _c
        .from('platform_staff')
        .select('is_owner, active, permissions, platform_roles(permissions)')
        .eq('user_id', u.id)
        .maybeSingle();
    final prof = await _c.from('profiles').select('status').eq('id', u.id).maybeSingle();
    final status = (prof?['status'] as String?) ?? 'pending';
    final active = s != null && s['active'] == true && status == 'approved';
    final role = s?['platform_roles'] as Map?;
    final perms = <String>{
      if (active && s['permissions'] != null) ...(s['permissions'] as List).cast<String>()
      else if (active && role != null) ...(role['permissions'] as List).cast<String>()
    };
    return Me(u.id, u.email ?? '', active && s['is_owner'] == true, active, perms, status);
  }

  @override
  Future<void> signIn(String e, String p) =>
      _c.auth.signInWithPassword(email: e, password: p);
  @override
  Future<void> signUp(String e, String p, String n) =>
      _c.auth.signUp(email: e, password: p, data: {'full_name': n});
  @override
  // Local scope: only this tab/session is revoked, not the same user's other sessions.
  Future<void> signOut() => _c.auth.signOut(scope: SignOutScope.local);
  @override
  Future<bool> claimOwner() async => (await _c.rpc('claim_platform_owner')) == true;
  @override
  Future<bool> claimInvite() async => (await _c.rpc('claim_staff_invite')) == true;

  @override
  Future<Rec> stats() async {
    final t = await tenants();
    final tk = await tickets();
    return {
      'tenants': t.length,
      'active': t.where((x) => x['status'] == 'active').length,
      'suspended': t.where((x) => x['status'] == 'suspended').length,
      'trial': t.where((x) => x['sub_status'] == 'trial').length,
      'paying': t.where((x) => x['sub_status'] == 'active').length,
      'mrr': t
          .where((x) => x['sub_status'] == 'active')
          .fold<num>(0, (a, x) => a + (x['price_egp'] as num? ?? 0)),
      'open_tickets': tk.where((x) => x['status'] == 'open').length,
    };
  }

  @override
  Future<List<Rec>> tenants() async {
    final r = _l(await _c
        .from('tenants')
        .select('id,name,status,created_at,subscriptions(plan_id,status,current_period_end,plans(name,price_egp))')
        .order('created_at', ascending: false));
    return r.map((t) {
      final s = t['subscriptions'];
      final sub = s is List ? (s.isEmpty ? null : s.first as Map) : s as Map?;
      final plan = sub?['plans'] as Map?;
      return {
        'id': t['id'],
        'name': t['name'],
        'status': t['status'],
        'created_at': t['created_at'],
        'plan_id': sub?['plan_id'],
        'plan_name': plan?['name'],
        'price_egp': plan?['price_egp'],
        'sub_status': sub?['status'],
        'period_end': sub?['current_period_end'],
      };
    }).toList();
  }

  @override
  Future<void> setTenantStatus(String id, String status) async {
    final r = await _c.from('tenants').update({'status': status}).eq('id', id).select();
    if ((r as List).isEmpty) throw 'غير مسموح لك بهذا الإجراء';
  }

  @override
  Future<List<Rec>> plans() async =>
      _l(await _c.from('plans').select().order('price_egp'));

  @override
  Future<void> savePlan(Rec p) async {
    final r = p['id'] == null
        ? await _c.from('plans').insert(p..remove('id')).select()
        : await _c.from('plans').update(p).eq('id', p['id']).select();
    if ((r as List).isEmpty) throw 'غير مسموح لك بهذا الإجراء';
  }

  @override
  Future<void> setSubscription(String t, String plan, String status) async {
    final r = await _c
        .from('subscriptions')
        .update({'plan_id': plan, 'status': status, 'updated_at': DateTime.now().toIso8601String()})
        .eq('tenant_id', t)
        .select();
    if ((r as List).isEmpty) throw 'غير مسموح لك بهذا الإجراء';
  }

  @override
  Future<List<Rec>> roles() async => _l(await _c.from('platform_roles').select().order('name'));

  @override
  Future<void> saveRole(String? id, String name, List<String> perms) async {
    final r = id == null
        ? await _c.from('platform_roles').insert({'name': name, 'permissions': perms}).select()
        : await _c.from('platform_roles').update({'name': name, 'permissions': perms}).eq('id', id).select();
    if ((r as List).isEmpty) throw 'للمالك فقط';
  }

  @override
  Future<List<Rec>> staff() async {
    // platform_staff has no foreign key to profiles (it points at auth.users), so PostgREST
    // cannot embed profiles; join the two lists here instead.
    final rows = _l(await _c
        .from('platform_staff')
        .select('user_id,is_owner,active,role_id,permissions,tasks,platform_roles(name,permissions)'));
    if (rows.isEmpty) return rows;
    final ids = rows.map((r) => '${r['user_id']}').toList();
    final profs = _l(await _c.from('profiles').select('id,email,full_name').inFilter('id', ids));
    final byId = {for (final p in profs) '${p['id']}': {'email': p['email'], 'full_name': p['full_name']}};
    return [for (final r in rows) {...r, 'profiles': byId['${r['user_id']}']}];
  }

  @override
  Future<List<Rec>> invites() async => _l(await _c.from('staff_invites').select('email,platform_roles(name)'));

  @override
  Future<void> inviteStaff(String email, String roleId) =>
      _c.rpc('owner_invite_staff', params: {'p_email': email, 'p_role': roleId});

  Future<void> _staffAdmin(Map<String, dynamic> body) async {
    try {
      await _c.functions.invoke('staff-admin', body: body);
    } on FunctionException catch (e) {
      final d = e.details;
      throw (d is Map && d['error'] != null) ? '${d['error']}' : 'تعذر تنفيذ الطلب (${e.status})';
    }
  }

  @override
  Future<void> createStaff(String email, String password, String name, String roleId, List<String> perms, String tasks) =>
      _staffAdmin({'action': 'create', 'email': email, 'password': password, 'name': name, 'role': roleId, 'perms': perms, 'tasks': tasks});
  @override
  Future<void> resetStaffPassword(String userId, String password) =>
      _staffAdmin({'action': 'reset', 'user_id': userId, 'password': password});
  @override
  Future<void> setStaffAccess(String userId, String roleId, List<String> perms, String tasks, bool active) =>
      _c.rpc('owner_set_staff_access', params: {'p_user': userId, 'p_role': roleId, 'p_perms': perms, 'p_tasks': tasks, 'p_active': active});
  @override
  Future<void> setStaffActive(String userId, String roleId, bool active) =>
      _c.rpc('owner_set_staff', params: {'p_user': userId, 'p_role': roleId, 'p_active': active});

  @override
  Future<List<Rec>> audit() async =>
      _l(await _c.from('audit_log').select().order('id', ascending: false).limit(200));

  @override
  Future<List<Rec>> tickets() async => _l(await _c
      .from('support_tickets')
      .select('id,subject,body,status,created_at,assigned_to,tenants(name)')
      .order('created_at', ascending: false));

  @override
  Future<void> setTicketStatus(String id, String status) async {
    final r = await _c.from('support_tickets').update({'status': status}).eq('id', id).select();
    if ((r as List).isEmpty) throw 'غير مسموح لك بهذا الإجراء';
  }

  @override
  Future<List<Rec>> supportAgents() async => _l(await _c.rpc('support_agents'));

  @override
  Future<void> assignTicket(String ticketId, String? userId) async {
    final r = await _c.from('support_tickets').update({'assigned_to': userId}).eq('id', ticketId).select();
    if ((r as List).isEmpty) throw 'غير مسموح لك بهذا الإجراء';
  }

  @override
  Future<Rec> reportSummary() async => Map<String, dynamic>.from(await _c.rpc('report_summary') as Map);

  @override
  Future<List<Rec>> accounts() async =>
      _l(await _c.from('profiles').select('id,email,full_name,status,created_at').order('created_at', ascending: false));

  @override
  Future<void> decideAccount(String userId, String status) =>
      _c.rpc('decide_account', params: {'p_user': userId, 'p_status': status});

  @override
  Future<Map<String, int>> ticketUnread() async => {
        for (final r in _l(await _c.rpc('ticket_unread'))) r['ticket_id'] as String: (r['n'] as num).toInt(),
      };

  @override
  Future<void> markTicketRead(String ticketId) => _c.rpc('mark_ticket_read', params: {'t': ticketId});

  @override
  Stream<void> changes(List<String> tables) {
    late final StreamController<void> ctl;
    RealtimeChannel? ch;
    ctl = StreamController<void>(
      onListen: () {
        final c = _c.channel('rt-${DateTime.now().microsecondsSinceEpoch}');
        for (final t in tables) {
          c.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: t, callback: (_) => ctl.add(null));
        }
        c.subscribe();
        ch = c;
      },
      onCancel: () async {
        final c = ch;
        if (c != null) await _c.removeChannel(c);
      },
    );
    return ctl.stream;
  }

  @override
  Future<List<Rec>> myTenants() async => _l(await _c
      .from('tenant_members')
      .select('role, tenants(id,name,status,tenant_settings(business_type),tenant_modules(module_code,enabled),subscriptions(status,current_period_end,plans(name)))')
      .eq('user_id', _c.auth.currentUser?.id ?? ''));

  @override
  Future<String> createTenant(String name, String plan, {String businessType = 'restaurant'}) async =>
      (await _c.rpc('create_tenant', params: {'p_name': name, 'p_plan_code': plan, 'p_business_type': businessType})) as String;

  @override
  Future<List<Rec>> items(String t) async =>
      _l(await _c.from('items').select().eq('tenant_id', t).order('created_at'));

  @override
  Future<void> addItem(String t, String name, num qty) =>
      _c.from('items').insert({'tenant_id': t, 'name': name, 'qty': qty});

  // ---- daily flow. Writes are server functions; their errors are mapped to Arabic messages.
  static const _orderErrors = {
    'invalid decant': 'الزجاجة لازم تكون بالقطعة والتفريغ لخامة بالمل',
    'invalid attribute': 'الخاصية أو القيمة مش مظبوطة',
    'invalid deal': 'سعر الاتفاق أو التواريخ مش مظبوطة',
    'invalid cart': 'السلة فاضية أو الاسم مش مظبوط',
    'too many held carts': 'عندك 50 سلة معلّقة، استرجع أو احذف منهم الأول',
    'feature is off': 'الميزة دي مقفولة من إعدادات المميزات',
    'order is closed': 'الطلب اتقفل',
    'invalid course': 'رقم الدور غير صالح',
    'invalid time': 'الميعاد غير صالح',
    'invalid reservation': 'بيانات الحجز غير صالحة',
    'invalid status': 'حالة غير صالحة',
    'invalid transfer': 'التحويل لازم يكون لفرع تاني ولنفس وحدة القياس',
    'branch name already used': 'اسم الفرع مستخدم قبل كده',
    'too many branches': 'وصلت للحد الأقصى من الفروع',
    'invalid date': 'تاريخ الصلاحية غير صالح',
    'insufficient stock': 'الكمية أكبر من الرصيد الحالي',
    'stocktake already posted': 'الجرد اتسجل قبل كده',
    'already received': 'الأمر اتستلم قبل كده',
    'order cancelled': 'الأمر ملغي',
    'unknown supplier': 'المورد غير موجود',
    'invalid category': 'اكتب الفئة (لحد 40 حرف)',
    'invalid reason': 'اكتب السبب (لحد 150 حرف)',
    'order already paid': 'الطلب ده اتسجل له تحصيل بطريقة تانية',
    'order is cancelled': 'الطلب ملغي',
    'a paid order cannot be cancelled': 'الطلب المدفوع مينفعش يتلغي',
    'invalid status change': 'حالة الطلب اتغيرت، حدّث الشاشة',
    'order cannot be cancelled': 'الطلب اتسلّم أو اتلغى قبل كده',
    'unknown or inactive menu item': 'صنف في الطلب اتوقف أو اتحذف، راجع القائمة',
    'phone already used by another customer': 'رقم التليفون ده مسجّل لعميل تاني',
    'customer not found': 'العميل مش موجود',
    'not enough points': 'رصيد النقاط مش كفاية',
    'invalid points': 'عدد النقاط غير صالح',
    'name required': 'اكتب الاسم',
    'cashier module is not enabled': 'وحدة الكاشير غير مفعلة في باقتك',
    'inventory module is not enabled': 'وحدة المخزون غير مفعلة في باقتك',
    'recipes module is not enabled': 'وحدة الوصفات غير مفعلة في باقتك',
    'invalid quantity': 'الكمية غير صالحة',
    'invalid recipe': 'الوصفة غير صالحة، راجع المكونات والكميات',
    'duplicate ingredient': 'المكوّن مكرر في الوصفة',
    'unknown raw material': 'مادة خام غير موجودة في نشاطك',
    'not allowed': 'غير مسموح أو الحساب موقوف',
    'discount above your limit': 'الخصم أعلى من الحد المسموح لك. اطلب من المدير',
    'approval is not valid': 'الموافقة انتهت أو اتستخدمت. اطلب موافقة جديدة',
    'invalid pin': 'الرقم السري لازم يكون من 4 لـ 6 أرقام',
    'discount reason required': 'اكتب سبب الخصم',
    'invalid discount': 'قيمة الخصم غير صالحة',
    'promotion not available': 'العرض ده مش متاح دلوقتي',
    'order below the promotion minimum': 'قيمة الطلب أقل من الحد الأدنى للعرض',
    'price list not available': 'قائمة الأسعار دي مش متاحة',
    'remove the discount first': 'شيل الخصم الأول وبعدين غيّر قائمة الأسعار',
    'payment does not match the amount due': 'مجموع الدفع مش مطابق للمطلوب',
    'invalid payment': 'بيانات الدفع غير صالحة',
    'nothing to pay': 'مفيش مبلغ مطلوب على الطلب',
    'not enough credit': 'الرصيد مش كفاية',
    'invalid code': 'كود الكارت غير صالح',
    'invalid feature': 'ميزة غير معروفة',
    'refund exceeds payment': 'المرتجع أكبر من المبلغ المدفوع',
    'restock needs a full refund': 'إرجاع المخزون لازم يكون مع مرتجع كامل',
    'already restocked': 'المخزون اترجّع قبل كده',
    'refund reason required': 'اكتب سبب المرتجع',
    'invalid refund': 'بيانات المرتجع غير صالحة',
    'order is not paid': 'الطلب ده لسه متدفعش',
    'invalid amount': 'المبلغ غير صالح',
  };

  Future<T> _order<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on PostgrestException catch (e) {
      final msg = e.message;
      if (msg.startsWith('insufficient stock: ')) {
        throw 'مخزون «${msg.substring(20)}» مش كفاية لبدء التحضير. زوّد الرصيد من المواد الخام الأول';
      }
      throw _orderErrors[msg] ?? 'تعذر تنفيذ العملية';
    } on Exception {
      // network down, timeout, expired session: nothing is known about the result, so say so
      throw kNetworkDown;
    }
  }

  @override
  Future<List<Rec>> customers(String t) async =>
      _l(await _c.from('customers').select('id,name,phone,note,active').eq('tenant_id', t).order('name'));

  @override
  Future<String> saveCustomer(String t, String? id, String name, String? phone, String? note) => _order(() async =>
      await _c.rpc('upsert_customer', params: {'p_tenant': t, 'p_name': name, 'p_phone': phone, 'p_note': note, 'p_id': id}) as String);

  @override
  Future<void> setOrderCustomer(String orderId, String? customerId) =>
      _order(() => _c.rpc('set_order_customer', params: {'p_order': orderId, 'p_customer': customerId}));

  @override
  Future<Rec> customerSummary(String id) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('customer_summary', params: {'p_customer': id}) as Map));

  @override
  Future<int> adjustLoyalty(String id, int delta, String reason) => _order(() async =>
      (await _c.rpc('adjust_loyalty', params: {'p_customer': id, 'p_delta': delta, 'p_reason': reason}) as num).toInt());

  @override
  Future<Map<String, bool>> features(String t) async {
    try {
      return {for (final r in _l(await _c.from('tenant_features').select('code,enabled').eq('tenant_id', t))) r['code'] as String: r['enabled'] == true};
    } catch (_) {
      return {}; // unreadable means everything stays visible
    }
  }

  @override
  Future<void> setFeature(String t, String code, bool on) => _order(() async {
        await _c.rpc('set_feature', params: {'p_tenant': t, 'p_code': code, 'p_on': on});
      });

  @override
  Future<Rec?> tenantProfile(String t) async {
    final r = await _c.from('tenant_profile').select().eq('tenant_id', t).maybeSingle();
    return r == null ? null : Map<String, dynamic>.from(r);
  }

  @override
  Future<void> saveOnboarding(String t, String city, String phone, int branches, String tax, List<String> names) => _order(() async {
        await _c.rpc('save_onboarding', params: {'p_tenant': t, 'p_city': city, 'p_phone': phone, 'p_branches': branches, 'p_tax': tax, 'p_branch_names': names});
      });

  @override
  Future<List<Rec>> myRequests(String t) async => _l(await _c.from('subscription_requests').select().eq('tenant_id', t).order('created_at', ascending: false));

  @override
  Future<void> requestUpgrade(String t, String plan, String phone, String note) => _order(() async {
        await _c.rpc('request_plan_upgrade', params: {'p_tenant': t, 'p_plan_code': plan, 'p_phone': phone, 'p_note': note});
      });

  @override
  Future<List<Rec>> subscriptionRequests() async => _l(await _c.from('subscription_requests').select().order('created_at', ascending: false).limit(200));

  @override
  Future<void> decideRequest(String id, bool approve, String note) => _order(() async {
        await _c.rpc('decide_plan_request', params: {'p_id': id, 'p_approve': approve, 'p_note': note});
      });

  @override
  Future<List<String>> myPerms(String t) async {
    try {
      return [for (final x in (await _c.rpc('tenant_my_perms', params: {'t': t}) as List)) '$x'];
    } catch (_) {
      return memberPerms.keys.toList(); // unreadable: the server still refuses what is not allowed
    }
  }

  @override
  Future<Rec> membersList(String t) => _order(() async => Map<String, dynamic>.from(await _c.rpc('tenant_members_list', params: {'t': t}) as Map));

  @override
  Future<String> addMember(String t, String email, List<String> perms, String name) => _order(() async =>
      '${await _c.rpc('tenant_add_member', params: {'t': t, 'p_email': email, 'p_perms': perms, 'p_name': name})}');

  @override
  Future<void> setMember(String t, String userId, List<String> perms, String name, bool active) => _order(() async {
        await _c.rpc('tenant_set_member', params: {'t': t, 'p_user': userId, 'p_perms': perms, 'p_name': name, 'p_active': active});
      });

  @override
  Future<void> removeMember(String t, String userId) => _order(() async {
        await _c.rpc('tenant_remove_member', params: {'t': t, 'p_user': userId});
      });

  @override
  Future<void> removeInvite(String t, String id) => _order(() async {
        await _c.rpc('tenant_remove_invite', params: {'t': t, 'p_id': id});
      });

  Future<void> _tenantStaffAdmin(Map<String, dynamic> body) async {
    try {
      await _c.functions.invoke('tenant-staff-admin', body: body);
    } on FunctionException catch (e) {
      final d = e.details;
      throw (d is Map && d['error'] != null) ? '${d['error']}' : 'تعذر تنفيذ الطلب (${e.status})';
    }
  }

  @override
  Future<void> createTenantStaff(String t, String email, String password, String name, List<String> perms) => _order(() =>
      _tenantStaffAdmin({'action': 'create', 'tenant_id': t, 'email': email, 'password': password, 'name': name, 'perms': perms}));

  @override
  Future<void> resetTenantStaffPassword(String t, String userId, String password) =>
      _order(() => _tenantStaffAdmin({'action': 'reset', 'tenant_id': t, 'user_id': userId, 'password': password}));

  @override
  Future<void> deleteTenantStaff(String t, String userId) =>
      _order(() => _tenantStaffAdmin({'action': 'delete', 'tenant_id': t, 'user_id': userId}));

  @override
  Future<int> claimTenantInvites() async {
    try { return (await _c.rpc('claim_invites') as num).toInt(); } catch (_) { return 0; }
  }

  @override
  Future<void> applyPreset(String t) async {
    try { await _c.rpc('apply_preset', params: {'p_tenant': t}); } catch (_) {}
  }

  @override
  Future<Rec> issueCredit(String t, String kind, String? customerId, String? code, String? name, num amount, String method) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('issue_credit', params: {'p_tenant': t, 'p_kind': kind, 'p_customer': customerId, 'p_code': code, 'p_name': name, 'p_amount': amount, 'p_method': method}) as Map));

  @override
  Future<Rec> creditBalance(String t, String? customerId, String? code) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('credit_balance', params: {'p_tenant': t, 'p_customer': customerId, 'p_code': code}) as Map));

  @override
  Future<Rec> refundToCredit(String orderId, num amount, String accountId, String reason) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('refund_to_credit', params: {'p_order': orderId, 'p_amount': amount, 'p_account': accountId, 'p_reason': reason}) as Map));

  @override
  Future<Rec> reportCredit(String t) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('report_credit', params: {'p_tenant': t}) as Map));

  @override
  Future<List<Rec>> menu(String t) async =>
      _l(await _c.from('menu_items').select('id,name,price,active,category_id,brand_id,barcode').eq('tenant_id', t).order('name'));

  @override
  Future<List<Rec>> promotions(String t) async =>
      _l(await _c.from('promotions').select('id,name,kind,value,min_total,active').eq('tenant_id', t).order('name'));

  @override
  Future<String> savePromotion(String t, String? id, String name, String kind, num value, num minTotal, bool active) => _order(() async {
        try {
          if (id == null) {
            final r = await _c.from('promotions').insert({'tenant_id': t, 'name': name, 'kind': kind, 'value': value, 'min_total': minTotal}).select('id').single();
            return r['id'] as String;
          }
          await _c.from('promotions').update({'name': name, 'kind': kind, 'value': value, 'min_total': minTotal, 'active': active}).eq('id', id);
          return id;
        } on PostgrestException catch (e) {
          throw e.code == '23505' ? 'في عرض بنفس الاسم' : 'تعذر حفظ العرض';
        }
      });

  @override
  Future<void> deletePromotion(String id) => _order(() async { await _c.from('promotions').delete().eq('id', id); });

  @override
  Future<List<Rec>> priceLists(String t) async =>
      _l(await _c.from('price_lists').select('id,name,active').eq('tenant_id', t).order('name'));

  @override
  Future<String> savePriceList(String t, String? id, String name, bool active) => _order(() async {
        try {
          if (id == null) {
            final r = await _c.from('price_lists').insert({'tenant_id': t, 'name': name}).select('id').single();
            return r['id'] as String;
          }
          await _c.from('price_lists').update({'name': name, 'active': active}).eq('id', id);
          return id;
        } on PostgrestException catch (e) {
          throw e.code == '23505' ? 'في قائمة أسعار بنفس الاسم' : 'تعذر حفظ القائمة';
        }
      });

  @override
  Future<void> deletePriceList(String id) => _order(() async { await _c.from('price_lists').delete().eq('id', id); });

  @override
  Future<List<Rec>> priceListItems(String listId) async =>
      _l(await _c.from('price_list_items').select('menu_item_id,variant_id,price').eq('price_list_id', listId));

  @override
  Future<void> setPriceListItems(String t, String listId, List<Map<String, dynamic>> rows) => _order(() async {
        await _c.from('price_list_items').delete().eq('price_list_id', listId);
        if (rows.isNotEmpty) {
          await _c.from('price_list_items').insert([for (final r in rows) {'tenant_id': t, 'price_list_id': listId, 'menu_item_id': r['menu_item_id'], 'variant_id': r['variant_id'], 'price': r['price']}]);
        }
      });

  @override
  Future<Rec> applyPromotion(String orderId, String? promotionId) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('apply_promotion', params: {'p_order': orderId, 'p_promo': promotionId}) as Map));

  @override
  Future<Rec> applyPriceList(String orderId, String? listId) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('apply_price_list', params: {'p_order': orderId, 'p_list': listId}) as Map));

  @override
  Future<List<Rec>> variants(String t) async {
    try {
      return _l(await _c.from('product_variants').select('id,menu_item_id,name,price,active').eq('tenant_id', t).order('created_at'));
    } on PostgrestException {
      return []; // older database without variants: the menu still works
    }
  }

  @override
  Future<void> saveVariants(String t, String itemId, List<Map<String, dynamic>> rows) async {
    try {
      final old = _l(await _c.from('product_variants').select('id').eq('menu_item_id', itemId));
      final keep = {for (final r in rows) if (r['id'] != null) r['id'] as String};
      for (final o in old) {
        if (!keep.contains(o['id'])) await _c.from('product_variants').delete().eq('id', o['id'] as String);
      }
      for (final r in rows) {
        if (r['id'] != null) {
          await _c.from('product_variants').update({'name': r['name'], 'price': r['price'], 'active': true}).eq('id', r['id'] as String);
        } else {
          await _c.from('product_variants').insert({'tenant_id': t, 'menu_item_id': itemId, 'name': r['name'], 'price': r['price']});
        }
      }
    } on PostgrestException catch (e) {
      throw e.code == '23505' ? 'اسم الحجم متكرر في نفس المنتج' : 'تعذر حفظ الأحجام';
    }
  }

  @override
  Future<List<Rec>> brands(String t) async =>
      _l(await _c.from('brands').select('id,name').eq('tenant_id', t).order('name'));

  @override
  Future<String> saveMenuItem(String t, String? id, String name, num price, bool active, {String? categoryId, String? barcode, String? brandName}) async {
    try {
      final bc = (barcode ?? '').trim();
      final bn = (brandName ?? '').trim();
      String? brandId;
      if (bn.isNotEmpty) {
        final found = _l(await _c.from('brands').select('id').eq('tenant_id', t).eq('name', bn));
        brandId = found.isNotEmpty ? found.first['id'] as String : (await _c.from('brands').insert({'tenant_id': t, 'name': bn}).select('id').single())['id'] as String;
      }
      final extra = {'barcode': bc.isEmpty ? null : bc, 'brand_id': brandId};
      if (id == null) {
        final r = await _c.from('menu_items').insert({'tenant_id': t, 'name': name, 'price': price, 'active': active, 'category_id': categoryId, ...extra}).select('id').single();
        return r['id'] as String;
      }
      await _c.from('menu_items').update({'name': name, 'price': price, 'active': active, 'category_id': categoryId, ...extra}).eq('id', id);
      return id;
    } on PostgrestException catch (e) {
      if (e.code == '23505' && (e.message.contains('barcode'))) throw 'الباركود ده مستخدم لصنف تاني';
      throw e.code == '23505' ? 'الصنف ده موجود بالاسم نفسه' : 'تعذر حفظ الصنف';
    }
  }

  @override
  Future<List<Rec>> categories(String t) async =>
      _l(await _c.from('menu_categories').select('id,name,sort_order').eq('tenant_id', t).order('sort_order').order('name'));

  @override
  Future<String> saveCategory(String t, String? id, String name) async {
    try {
      if (id == null) {
        final r = await _c.from('menu_categories').insert({'tenant_id': t, 'name': name}).select('id').single();
        return r['id'] as String;
      }
      await _c.from('menu_categories').update({'name': name}).eq('id', id);
      return id;
    } on PostgrestException catch (e) {
      throw e.code == '23505' ? 'التصنيف ده موجود بالاسم نفسه' : 'تعذر حفظ التصنيف';
    }
  }

  @override
  Future<void> deleteCategory(String id) async {
    try {
      await _c.from('menu_categories').delete().eq('id', id);
    } on PostgrestException {
      throw 'تعذر حذف التصنيف';
    }
  }

  @override
  Future<List<Rec>> materials(String t) async =>
      _l(await _c.from('raw_materials').select('id,name,unit,stock,min_stock,active,kind,product_id,branch_id').eq('tenant_id', t).order('name'));

  @override
  Future<String> saveMaterial(String t, String? id, String name, String unit, num minStock, bool active) async {
    try {
      if (id == null) {
        final r = await _c.from('raw_materials').insert({'tenant_id': t, 'name': name, 'unit': unit, 'min_stock': minStock, 'active': active}).select('id').single();
        return r['id'] as String;
      }
      await _c.from('raw_materials').update({'name': name, 'min_stock': minStock, 'active': active}).eq('id', id);
      return id;
    } on PostgrestException catch (e) {
      throw e.code == '23505' ? 'المادة دي موجودة بالاسم نفسه' : 'تعذر حفظ المادة الخام';
    }
  }

  @override
  Future<num> adjustStock(String id, num delta, String reason, String? note) => _order(() async =>
      (await _c.rpc('adjust_stock', params: {'p_material': id, 'p_delta': delta, 'p_reason': reason, 'p_note': note}) as num));

  @override
  Future<List<Rec>> recipes(String t) async =>
      _l(await _c.from('recipe_items').select('menu_item_id,raw_material_id,qty').eq('tenant_id', t));

  @override
  Future<void> setRecipe(String id, List<Map<String, dynamic>> lines) =>
      _order(() => _c.rpc('set_recipe', params: {'p_item': id, 'p_lines': lines}));

  @override
  Future<List<Rec>> stockMovements(String id) async =>
      _l(await _c.from('stock_movements').select('id,delta,reason,note,created_at').eq('raw_material_id', id).order('id', ascending: false).limit(30));

  @override
  Future<List<Rec>> materialCosts(String t) async =>
      _l(await _c.from('material_costs').select('raw_material_id,avg_cost').eq('tenant_id', t));

  @override
  Future<void> setMaterialCost(String id, num? unitCost) =>
      _order(() => _c.rpc('set_material_cost', params: {'p_material': id, 'p_unit_cost': unitCost}));

  @override
  Future<Rec> receivePurchase(String t, String? supplier, String? note, List<Map<String, dynamic>> lines, String key, {String? supplierId}) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('receive_purchase', params: {'p_tenant': t, 'p_supplier': supplier, 'p_note': note, 'p_lines': lines, 'p_key': key, 'p_supplier_id': supplierId}) as Map));

  @override
  Future<List<Rec>> suppliers(String t) async =>
      _l(await _c.from('suppliers').select('id,name,phone,active').eq('tenant_id', t).order('name'));

  @override
  Future<String> saveSupplier(String t, String name) async {
    try {
      final r = await _c.from('suppliers').insert({'tenant_id': t, 'name': name}).select('id').single();
      return r['id'] as String;
    } on PostgrestException catch (e) {
      throw e.code == '23505' ? 'المورد ده موجود بالاسم نفسه' : 'تعذر حفظ المورد';
    }
  }

  @override
  Future<void> linkMaterialProduct(String id, String? productId) async {
    try {
      await _c.from('raw_materials').update({'product_id': productId, 'kind': productId == null ? 'ingredient' : 'product'}).eq('id', id);
    } on PostgrestException catch (e) {
      throw e.code == '23505' ? 'المنتج ده مربوط بمادة تانية' : 'تعذر الربط';
    }
  }

  @override
  Future<List<Rec>> purchases(String t) async => _l(await _c
      .from('purchases')
      .select('id,supplier,supplier_id,note,purchased_on,total,created_at,purchase_items(raw_material_id,qty,line_total)')
      .eq('tenant_id', t)
      .order('created_at', ascending: false)
      .limit(60));

  @override
  Future<List<Rec>> openOrders(String t) async {
    final rows = _l(await _c
        .from('orders')
        .select('id,number,status,table_label,note,total,discount_amount,discount_reason,payment_method,paid_at,created_at,customer_id,order_items(id,name,qty,unit_price,course),fired_courses')
        .eq('tenant_id', t)
        .or('status.in.(new,preparing,ready),and(status.eq.served,paid_at.is.null)')
        .order('created_at'));
    final st = await _c.from('tenant_settings').select('tax_rate,tax_inclusive').eq('tenant_id', t).maybeSingle();
    final rate = (st?['tax_rate'] as num?) ?? 0, incl = (st?['tax_inclusive'] as bool?) ?? true;
    for (final o in rows) {
      o['due'] = amountDue((o['total'] as num), (o['discount_amount'] as num?) ?? 0, taxRate: rate, taxInclusive: incl);
    }
    return rows;
  }

  @override
  Future<Rec> createOrder(String t, String? table, String? note, List<Map<String, dynamic>> lines, String key) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('create_order', params: {'p_tenant': t, 'p_table': table, 'p_note': note, 'p_lines': lines, 'p_key': key}) as Map));

  @override
  Future<void> setOrderStatus(String id, String status) =>
      _order(() => _c.rpc('set_order_status', params: {'p_order': id, 'p_status': status}));

  @override
  Future<void> payOrder(String id, String method) =>
      _order(() => _c.rpc('pay_order', params: {'p_order': id, 'p_method': method}));

  @override
  Future<Rec> applyDiscount(String id, String kind, num value, String reason) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('apply_discount', params: {'p_order': id, 'p_kind': kind, 'p_value': value, 'p_reason': reason}) as Map));

  @override
  Future<void> paySplit(String id, List<Map<String, dynamic>> lines) =>
      _order(() => _c.rpc('pay_order_split', params: {'p_order': id, 'p_lines': lines}));

  @override
  Future<Rec> refundOrder(String id, num amount, String method, String reason, bool restock) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('refund_order', params: {'p_order': id, 'p_amount': amount, 'p_method': method, 'p_reason': reason, 'p_restock': restock}) as Map));

  @override
  Future<Rec> reportV2(String t, DateTime? day) => _order(() async {
        final d = day == null ? null : '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
        return Map<String, dynamic>.from(await _c.rpc('report_v2', params: {'p_tenant': t, 'p_day': d}) as Map);
      });

  @override
  Future<List<Rec>> paidOrders(String t) async {
    final since = DateTime.now().toUtc().subtract(const Duration(days: 2)).toIso8601String();
    final rows = _l(await _c.from('orders').select('id,number,total,discount_amount,tax_amount,refunded_total,payment_method,paid_at')
        .eq('tenant_id', t).not('paid_at', 'is', null).gte('paid_at', since).order('paid_at', ascending: false).limit(50));
    for (final o in rows) { o['due'] = (o['total'] as num) - ((o['discount_amount'] as num?) ?? 0) + ((o['tax_amount'] as num?) ?? 0); }
    return rows;
  }

  @override
  Future<Rec> salesSettings(String t) async =>
      Map<String, dynamic>.from(await _c.from('tenant_settings').select('cashier_discount_cap,tax_rate,tax_inclusive').eq('tenant_id', t).single());

  @override
  Future<void> saveSalesSettings(String t, num cap, num taxRate, bool inclusive) async {
    try {
      await _c.from('tenant_settings').update({'cashier_discount_cap': cap, 'tax_rate': taxRate, 'tax_inclusive': inclusive, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('tenant_id', t);
    } on PostgrestException {
      throw 'تعذر حفظ الإعدادات. راجع القيم (٠ إلى ١٠٠)';
    }
  }

  @override
  Future<Rec?> currentShift(String t) async {
    final r = await _c.from('shifts').select('id,opened_at,opening_cash').eq('tenant_id', t).isFilter('closed_at', null).maybeSingle();
    return r == null ? null : Map<String, dynamic>.from(r);
  }

  @override
  Future<void> openShift(String t, num opening) => _order(() => _c.rpc('open_shift', params: {'p_tenant': t, 'p_opening': opening}));

  @override
  Future<Rec> closeShift(String id, num counted, String? note) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('close_shift', params: {'p_shift': id, 'p_counted': counted, 'p_note': note}) as Map));

  @override
  Future<Rec> dailyReport(String t, DateTime? day) => _order(() async {
        final d = day == null ? null : '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
        return Map<String, dynamic>.from(await _c.rpc('daily_report', params: {'p_tenant': t, 'p_day': d}) as Map);
      });

  @override
  Future<void> openTicket(String t, String s, String b) async {
    final r = await _c.from('support_tickets').insert({'tenant_id': t, 'subject': s, 'body': b}).select('id').single();
    if (b.trim().isNotEmpty) await addTicketMessage(r['id'] as String, b, fromStaff: false);
  }

  @override
  Future<List<Rec>> tenantTickets(String t) async =>
      _l(await _c.from('support_tickets').select('id,subject,status,created_at').eq('tenant_id', t).order('created_at', ascending: false));

  @override
  Future<List<Rec>> ticketMessages(String id) async =>
      _l(await _c.from('ticket_messages').select('id,author,author_name,from_staff,internal,body,created_at').eq('ticket_id', id).order('created_at'));

  @override
  Future<void> addTicketMessage(String id, String body, {required bool fromStaff, bool internal = false}) =>
      _c.from('ticket_messages').insert({'ticket_id': id, 'body': body, 'from_staff': fromStaff, 'internal': internal});

  @override
  Future<num> recordWaste(String materialId, num qty, String reason) => _order(() async =>
      (await _c.rpc('record_waste', params: {'p_material': materialId, 'p_qty': qty, 'p_reason': reason}) as num));

  @override
  Future<List<Rec>> wasteReport(String t) => _order(() async =>
      _l(await _c.rpc('waste_report', params: {'p_tenant': t, 'p_from': null, 'p_to': null})));

  @override
  Future<String> startStocktake(String t, String key) => _order(() async =>
      (await _c.rpc('start_stocktake', params: {'p_tenant': t, 'p_key': key})) as String);

  @override
  Future<void> setStocktakeCount(String sessionId, String materialId, num counted) => _order(() =>
      _c.rpc('set_stocktake_count', params: {'p_session': sessionId, 'p_material': materialId, 'p_counted': counted}));

  @override
  Future<Rec> postStocktake(String sessionId) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('post_stocktake', params: {'p_session': sessionId}) as Map));

  @override
  Future<List<Rec>> purchaseOrders(String t) async => _l(await _c.from('purchase_orders')
      .select('id,supplier_id,status,note,expected_on,created_at,purchase_order_items(raw_material_id,qty,est_total)')
      .eq('tenant_id', t).order('created_at', ascending: false));

  @override
  Future<String> createPurchaseOrder(String t, String? supplierId, String? note, List<Map<String, dynamic>> lines, String key) => _order(() async =>
      (await _c.rpc('create_purchase_order', params: {'p_tenant': t, 'p_supplier': supplierId, 'p_note': note, 'p_expected': null, 'p_lines': lines, 'p_key': key})) as String);

  @override
  Future<void> cancelPurchaseOrder(String id) => _order(() => _c.rpc('cancel_purchase_order', params: {'p_po': id}));

  @override
  Future<Rec> receivePurchaseOrder(String id, {List<Map<String, dynamic>>? lines}) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('receive_purchase_order', params: {'p_po': id, 'p_lines': lines}) as Map));

  @override
  Future<void> paySupplier(String t, String supplierId, num amount, String? note, String key) => _order(() =>
      _c.rpc('pay_supplier', params: {'p_tenant': t, 'p_supplier': supplierId, 'p_amount': amount, 'p_note': note, 'p_key': key}));

  @override
  Future<List<Rec>> supplierBalances(String t) => _order(() async =>
      _l(await _c.rpc('supplier_balances', params: {'p_tenant': t})));

  @override
  Future<List<Rec>> expenses(String t) async => _l(await _c.from('expenses')
      .select('id,amount,category,note,spent_on,voided_at').eq('tenant_id', t).order('spent_on', ascending: false).order('created_at', ascending: false).limit(200));

  @override
  Future<String> recordExpense(String t, num amount, String category, String? note, String key) => _order(() async =>
      (await _c.rpc('record_expense', params: {'p_tenant': t, 'p_amount': amount, 'p_category': category, 'p_note': note, 'p_day': null, 'p_key': key})) as String);

  @override
  Future<void> voidExpense(String id) => _order(() => _c.rpc('void_expense', params: {'p_expense': id}));

  @override
  Future<Rec> expenseReport(String t) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('expense_report', params: {'p_tenant': t, 'p_from': null, 'p_to': null}) as Map));

  @override
  Future<List<Rec>> modifiers(String t) async {
    try {
      return _l(await _c.from('modifiers').select('id,name,price,active').eq('tenant_id', t).order('created_at'));
    } catch (_) {
      return []; // older database without add-ons: the menu still works
    }
  }

  @override
  Future<void> saveModifier(String t, String? id, String name, num price, bool active) => _order(() async {
        if (id == null) {
          await _c.from('modifiers').insert({'tenant_id': t, 'name': name, 'price': price});
        } else {
          await _c.from('modifiers').update({'name': name, 'price': price, 'active': active}).eq('id', id);
        }
      });

  @override
  Future<void> deleteModifier(String id) => _order(() => _c.from('modifiers').delete().eq('id', id));

  @override
  Future<void> recordTip(String orderId, String method, num amount) => _order(() => _c.rpc('record_tip', params: {'p_order': orderId, 'p_method': method, 'p_amount': amount}));

  @override
  Future<Rec> tipReport(String t) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('tip_report', params: {'p_tenant': t, 'p_from': null, 'p_to': null}) as Map));

  @override
  Future<Rec> payTable(String t, String table, String method) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('pay_table', params: {'p_tenant': t, 'p_table': table, 'p_method': method}) as Map));

  @override
  Future<List<Rec>> bundleComponents(String t) async =>
      _l(await _c.from('bundle_components').select('bundle_item_id,component_item_id,qty').eq('tenant_id', t));

  @override
  Future<void> setBundle(String itemId, List<Map<String, dynamic>> components) =>
      _order(() => _c.rpc('set_bundle', params: {'p_item': itemId, 'p_components': components}));

  @override
  Future<List<Rec>> orderLines(String orderId) async {
    final rows = _l(await _c.from('order_items').select('id,name,qty,unit_price').eq('order_id', orderId).order('name').order('id'));
    final ret = _l(await _c.from('exchange_returns').select('order_item_id,qty').eq('order_id', orderId));
    for (final r in rows) { r['returned'] = ret.where((x) => x['order_item_id'] == r['id']).fold<int>(0, (a, x) => a + (x['qty'] as int)); }
    return rows;
  }

  @override
  Future<Rec> exchangeOrder(String orderId, List<Map<String, dynamic>> returns, List<Map<String, dynamic>> newLines, String method, bool restock, String key) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('exchange_order', params: {'p_order': orderId, 'p_returns': returns, 'p_new_lines': newLines, 'p_method': method, 'p_restock': restock, 'p_key': key}) as Map));

  @override
  Future<void> setMyPin(String t, String pin) => _order(() => _c.rpc('set_my_pin', params: {'p_tenant': t, 'p_pin': pin}));

  @override
  Future<bool> hasMyPin(String t) async => (await _c.rpc('has_my_pin', params: {'p_tenant': t})) == true;

  @override
  Future<List<Rec>> listApprovers(String t) async => _l(await _c.rpc('list_approvers', params: {'p_tenant': t}));

  @override
  Future<Rec> requestApproval(String orderId, String action, String approverId, String pin) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('request_approval', params: {'p_order': orderId, 'p_action': action, 'p_approver': approverId, 'p_pin': pin}) as Map));

  @override
  Future<Rec> applyDiscountApproved(String id, String kind, num value, String reason, String approval) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('apply_discount_approved', params: {'p_order': id, 'p_kind': kind, 'p_value': value, 'p_reason': reason, 'p_approval': approval}) as Map));

  @override
  Future<Rec> refundOrderApproved(String id, num amount, String method, String reason, bool restock, String approval) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('refund_order_approved', params: {'p_order': id, 'p_amount': amount, 'p_method': method, 'p_reason': reason, 'p_restock': restock, 'p_approval': approval}) as Map));

  @override
  Future<Rec> replayOffline(String t, String? table, String? note, List<Map<String, dynamic>> lines, String key, DateTime takenAt) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('replay_offline_order', params: {'p_tenant': t, 'p_table': table, 'p_note': note, 'p_lines': lines, 'p_key': key, 'p_taken_at': takenAt.toUtc().toIso8601String()}) as Map));

  @override
  Future<List<Rec>> openShortfalls(String t) async => _l(await _c.rpc('open_shortfalls', params: {'p_tenant': t}));

  @override
  Future<void> resolveShortfall(String id) => _order(() => _c.rpc('resolve_shortfall', params: {'p_id': id}));

  @override
  Future<List<Rec>> branches(String t) async =>
      _l(await _c.from('branches').select('id,name,is_default').eq('tenant_id', t).eq('active', true).order('created_at'));

  @override
  Future<String> createBranch(String t, String name) =>
      _order(() async => '${await _c.rpc('create_branch', params: {'p_tenant': t, 'p_name': name})}');

  @override
  Future<Rec> transferStock(String materialId, String toBranchId, num qty, String? note, String key) => _order(() async {
        final to = await _c.rpc('branch_material', params: {'p_material': materialId, 'p_branch': toBranchId});
        return Map<String, dynamic>.from(await _c.rpc('transfer_stock', params: {'p_from': materialId, 'p_to': to, 'p_qty': qty, 'p_note': note, 'p_key': key}) as Map);
      });

  @override
  Future<String> addBatch(String materialId, num qty, DateTime? expiresOn, String? note) => _order(() async => '${await _c.rpc('add_batch', params: {
        'p_material': materialId,
        'p_qty': qty,
        'p_expires_on': expiresOn == null ? null : '${expiresOn.year.toString().padLeft(4, '0')}-${expiresOn.month.toString().padLeft(2, '0')}-${expiresOn.day.toString().padLeft(2, '0')}',
        'p_note': note,
      })}');

  @override
  Future<List<Rec>> expiringBatches(String t, int days) async => _l(await _c.rpc('expiring_batches', params: {'p_tenant': t, 'p_days': days}));

  @override
  Future<num> writeOffBatch(String id) => _order(() async => (await _c.rpc('write_off_batch', params: {'p_batch': id})) as num);

  @override
  Future<void> setItemCourse(String itemId, int course) => _order(() => _c.rpc('set_item_course', params: {'p_item': itemId, 'p_course': course}));

  @override
  Future<int> fireNextCourse(String orderId) => _order(() async => (await _c.rpc('fire_next_course', params: {'p_order': orderId})) as int);

  @override
  Future<List<Rec>> reservations(String t, DateTime from) async => _l(await _c
      .from('reservations')
      .select('id,name,phone,party,at,table_label,note,status')
      .eq('tenant_id', t)
      .gte('at', from.toUtc().toIso8601String())
      .order('at')
      .limit(200));

  @override
  Future<String> createReservation(String t, String name, String? phone, int party, DateTime at, String? table, String? note) => _order(() async =>
      '${await _c.rpc('create_reservation', params: {'p_tenant': t, 'p_name': name, 'p_phone': phone, 'p_party': party, 'p_at': at.toUtc().toIso8601String(), 'p_table': table, 'p_note': note})}');

  @override
  Future<void> setReservationStatus(String id, String status) => _order(() => _c.rpc('set_reservation_status', params: {'p_id': id, 'p_status': status}));

  @override
  Future<List<Rec>> menuEngineering(String t, DateTime? from, DateTime? to) async {
    String? d(DateTime? x) => x == null ? null : '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    return _l(await _c.rpc('menu_engineering', params: {'p_tenant': t, 'p_from': d(from), 'p_to': d(to)}));
  }

  @override
  Future<List<Rec>> seasonReport(String t) async {
    final f = DateTime.now().subtract(const Duration(days: 90));
    return _l(await _c.rpc('season_report', params: {'p_tenant': t, 'p_from': '${f.year.toString().padLeft(4, '0')}-${f.month.toString().padLeft(2, '0')}-${f.day.toString().padLeft(2, '0')}', 'p_to': null}));
  }

  @override
  Future<void> setItemSeason(String itemId, String? season) async {
    await _order(() => _c.rpc('set_item_season', params: {'p_item': itemId, 'p_season': season ?? ''}));
  }

  @override
  Future<List<Rec>> sizeCurve(String t, String itemId) async => _l(await _c.rpc('size_curve', params: {'p_tenant': t, 'p_item': itemId, 'p_from': null, 'p_to': null}));

  @override
  Future<Rec> decantBottles(String bottle, String ml, num bottles, num mlPerBottle, String key) => _order(() async =>
      Map<String, dynamic>.from(await _c.rpc('decant_bottles', params: {'p_bottle': bottle, 'p_ml': ml, 'p_bottles': bottles, 'p_ml_per_bottle': mlPerBottle, 'p_key': key}) as Map));

  @override
  Future<List<Rec>> itemAttributes(String t, String itemId) async => _l(await _c.from('item_attributes').select('key,value').eq('tenant_id', t).eq('menu_item_id', itemId).order('key'));

  @override
  Future<void> setItemAttribute(String itemId, String key, String value) => _order(() => _c.rpc('set_item_attribute', params: {'p_item': itemId, 'p_key': key, 'p_value': value}));

  @override
  Future<String> holdCart(String t, String label, List<Map<String, dynamic>> lines) => _order(() async => (await _c.rpc('hold_cart', params: {'p_tenant': t, 'p_label': label, 'p_lines': lines})) as String);

  @override
  Future<List<Rec>> heldCarts(String t) async => _l(await _c.from('held_carts').select('id,label,created_at').eq('tenant_id', t).order('created_at', ascending: false));

  @override
  Future<List<dynamic>> recallCart(String id) => _order(() async => (await _c.rpc('recall_cart', params: {'p_id': id})) as List<dynamic>);

  @override
  Future<List<Rec>> supplierDeals(String t) async => _l(await _c.from('supplier_deals').select('id,supplier_id,raw_material_id,unit_price,valid_from,valid_to,note,suppliers(name),raw_materials(name,unit)').eq('tenant_id', t).order('created_at', ascending: false));

  @override
  Future<void> saveSupplierDeal(String? id, String supplierId, String materialId, num price, DateTime? from, DateTime? to, String? note) {
    String? d(DateTime? x) => x == null ? null : '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    return _order(() => _c.rpc('upsert_supplier_deal', params: {'p_id': id, 'p_supplier': supplierId, 'p_material': materialId, 'p_price': price, 'p_from': d(from), 'p_to': d(to), 'p_note': note}));
  }

  @override
  Future<void> removeSupplierDeal(String id) => _order(() => _c.rpc('remove_supplier_deal', params: {'p_id': id}));

  @override
  Future<List<Rec>> costChanges(String t) async => _l(await _c.from('material_cost_history').select('old_cost,new_cost,changed_at,raw_materials(name,unit)').eq('tenant_id', t).order('id', ascending: false).limit(60));
}
