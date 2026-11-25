typedef Rec = Map<String, dynamic>;

const allPermissions = <String, String>{
  'customers.view': 'عرض العملاء',
  'customers.edit': 'تعديل العملاء وإيقافهم',
  'subscriptions.view': 'عرض الاشتراكات',
  'subscriptions.edit': 'تعديل الاشتراكات',
  'plans.view': 'عرض الباقات',
  'plans.edit': 'تعديل الباقات',
  'support.view': 'عرض الدعم',
  'support.edit': 'الرد على الدعم',
  'reports.view': 'التقارير',
  'audit.view': 'سجل العمليات',
};

class Me {
  final String id;
  final String email;
  final bool isOwner;
  final bool isStaff;
  final Set<String> perms;
  const Me(this.id, this.email, this.isOwner, this.isStaff, this.perms);
  bool can(String p) => isOwner || perms.contains(p);
}

/// Every method is enforced server-side by Postgres RLS in the Supabase
/// implementation. The UI only mirrors what the server will allow.
abstract class Repo {
  bool get isDemo;
  Future<Me?> currentUser();
  Future<void> signIn(String email, String password);
  Future<void> signUp(String email, String password, String name);
  Future<void> signOut();
  Future<bool> claimOwner();
  Future<bool> claimInvite();

  // platform admin
  Future<Rec> stats();
  Future<List<Rec>> tenants();
  Future<void> setTenantStatus(String id, String status);
  Future<List<Rec>> plans();
  Future<void> savePlan(Rec plan);
  Future<void> setSubscription(String tenantId, String planId, String status);
  Future<List<Rec>> roles();
  Future<void> saveRole(String? id, String name, List<String> perms);
  Future<List<Rec>> staff();
  Future<List<Rec>> invites();
  Future<void> inviteStaff(String email, String roleId);
  Future<void> setStaffActive(String userId, String roleId, bool active);
  Future<List<Rec>> audit();
  Future<List<Rec>> tickets();
  Future<void> setTicketStatus(String id, String status);

  // tenant side
  Future<List<Rec>> myTenants();
  Future<String> createTenant(String name, String planCode);
  Future<List<Rec>> items(String tenantId);
  Future<void> addItem(String tenantId, String name, num qty);
  Future<void> openTicket(String tenantId, String subject, String body);
  Future<List<Rec>> tenantTickets(String tenantId);
  Future<List<Rec>> ticketMessages(String ticketId);
  Future<void> addTicketMessage(String ticketId, String body, {required bool fromStaff, bool internal = false});
}
