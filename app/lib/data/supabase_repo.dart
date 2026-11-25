import 'package:supabase_flutter/supabase_flutter.dart';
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
        .select('is_owner, active, platform_roles(permissions)')
        .eq('user_id', u.id)
        .maybeSingle();
    final active = s != null && s['active'] == true;
    final role = s?['platform_roles'] as Map?;
    final perms = <String>{
      if (active && role != null) ...(role['permissions'] as List).cast<String>()
    };
    return Me(u.id, u.email ?? '', active && s['is_owner'] == true, active, perms);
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
  Future<List<Rec>> staff() async => _l(await _c
      .from('platform_staff')
      .select('user_id,is_owner,active,role_id,profiles(email,full_name),platform_roles(name)'));

  @override
  Future<List<Rec>> invites() async => _l(await _c.from('staff_invites').select('email,platform_roles(name)'));

  @override
  Future<void> inviteStaff(String email, String roleId) =>
      _c.rpc('owner_invite_staff', params: {'p_email': email, 'p_role': roleId});

  @override
  Future<void> setStaffActive(String userId, String roleId, bool active) =>
      _c.rpc('owner_set_staff', params: {'p_user': userId, 'p_role': roleId, 'p_active': active});

  @override
  Future<List<Rec>> audit() async =>
      _l(await _c.from('audit_log').select().order('id', ascending: false).limit(200));

  @override
  Future<List<Rec>> tickets() async => _l(await _c
      .from('support_tickets')
      .select('id,subject,body,status,created_at,tenants(name)')
      .order('created_at', ascending: false));

  @override
  Future<void> setTicketStatus(String id, String status) async {
    final r = await _c.from('support_tickets').update({'status': status}).eq('id', id).select();
    if ((r as List).isEmpty) throw 'غير مسموح لك بهذا الإجراء';
  }

  @override
  Future<List<Rec>> myTenants() async => _l(await _c
      .from('tenant_members')
      .select('role, tenants(id,name,status,subscriptions(status,current_period_end,plans(name)))'));

  @override
  Future<String> createTenant(String name, String plan) async =>
      (await _c.rpc('create_tenant', params: {'p_name': name, 'p_plan_code': plan})) as String;

  @override
  Future<List<Rec>> items(String t) async =>
      _l(await _c.from('items').select().eq('tenant_id', t).order('created_at'));

  @override
  Future<void> addItem(String t, String name, num qty) =>
      _c.from('items').insert({'tenant_id': t, 'name': name, 'qty': qty});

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
      _l(await _c.from('ticket_messages').select('id,from_staff,internal,body,created_at').eq('ticket_id', id).order('created_at'));

  @override
  Future<void> addTicketMessage(String id, String body, {required bool fromStaff, bool internal = false}) =>
      _c.from('ticket_messages').insert({'ticket_id': id, 'body': body, 'from_staff': fromStaff, 'internal': internal});
}
