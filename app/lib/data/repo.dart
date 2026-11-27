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

/// Permissions an owner can give a tenant user. The server checks them in the sales functions.
const memberPerms = <String, String>{
  'sell': 'بيع وتحصيل وتحضير الطلبات',
  'discount': 'الخصومات',
  'shifts': 'فتح وقفل الوردية',
  'reports': 'التقارير والأرباح',
  'customers': 'العملاء والولاء',
  'credit': 'الرصيد وكروت الهدايا',
};

/// Ready-made sets the owner can start from.
const memberPresets = <String, List<String>>{
  'كاشير': ['sell', 'shifts', 'customers', 'credit'],
  'ويتر': ['sell'],
  'مشرف وردية': ['sell', 'discount', 'shifts', 'customers', 'credit', 'reports'],
  'محاسب': ['reports', 'customers'],
};

class Me {
  final String id;
  final String email;
  final bool isOwner;
  final bool isStaff;
  final Set<String> perms;
  /// Account approval decided by the platform owner: pending | approved | rejected.
  final String status;
  const Me(this.id, this.email, this.isOwner, this.isStaff, this.perms, [this.status = 'approved']);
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
  Future<void> createStaff(String email, String password, String name, String roleId, List<String> perms, String tasks);
  Future<void> resetStaffPassword(String userId, String password);
  Future<void> setStaffAccess(String userId, String roleId, List<String> perms, String tasks, bool active);
  Future<List<Rec>> audit();
  Future<List<Rec>> tickets();
  Future<void> setTicketStatus(String id, String status);

  // ticket assignment, reports
  Future<List<Rec>> supportAgents();
  Future<void> assignTicket(String ticketId, String? userId);
  Future<Rec> reportSummary();

  // account approval (owner / customers.edit)
  Future<List<Rec>> accounts();
  Future<void> decideAccount(String userId, String status);

  // support: unread counts (per signed-in person) and live updates
  Future<Map<String, int>> ticketUnread();
  Future<void> markTicketRead(String ticketId);
  /// Emits whenever one of the tables changes (Supabase Realtime; RLS-filtered per user).
  Stream<void> changes(List<String> tables);

  // tenant side
  Future<List<Rec>> myTenants();
  Future<String> createTenant(String name, String planCode, {String businessType = 'restaurant'});
  Future<List<Rec>> items(String tenantId);
  Future<void> addItem(String tenantId, String name, num qty);

  // restaurant/cafe daily flow: menu -> order -> preparation -> cashier -> report
  Future<List<Rec>> menu(String tenantId);
  /// Returns the product id. [categoryId] null means no category.
  /// [barcode] and [brandName] are optional (empty = none). A new brand name creates the brand (owner / manager).
  Future<String> saveMenuItem(String tenantId, String? id, String name, num price, bool active, {String? categoryId, String? barcode, String? brandName});
  Future<List<Rec>> brands(String tenantId);
  /// Every variant (size, flavour) of the business: id, menu_item_id, name, price, active.
  Future<List<Rec>> variants(String tenantId);

  // promotions and price lists (owner / manager write, everyone in the business reads)
  Future<List<Rec>> promotions(String tenantId);
  /// [kind] is percent or amount. Returns the promotion id.
  Future<String> savePromotion(String tenantId, String? id, String name, String kind, num value, num minTotal, bool active);
  Future<void> deletePromotion(String id);
  Future<List<Rec>> priceLists(String tenantId);
  Future<String> savePriceList(String tenantId, String? id, String name, bool active);
  Future<void> deletePriceList(String id);
  /// Prices of one list: menu_item_id, variant_id (null = the product itself), price.
  Future<List<Rec>> priceListItems(String listId);
  /// Replaces the prices of a list. A product left out keeps its menu price.
  Future<void> setPriceListItems(String tenantId, String listId, List<Map<String, dynamic>> rows);
  /// On an unpaid order. [promotionId] null removes the promotion. Returns discount and payable.
  Future<Rec> applyPromotion(String orderId, String? promotionId);
  /// On an unpaid order without a discount. [listId] null puts the lines back to menu prices. Returns total and payable.
  Future<Rec> applyPriceList(String orderId, String? listId);
  /// Replaces the variants of one product with [rows] (each: optional id, name, price). Rows left out are deleted;
  /// past orders keep their line name and price. Empty list = the product has no variants.
  Future<void> saveVariants(String tenantId, String menuItemId, List<Map<String, dynamic>> rows);
  Future<List<Rec>> categories(String tenantId);
  Future<String> saveCategory(String tenantId, String? id, String name);
  /// Products in the category are kept and become uncategorised.
  Future<void> deleteCategory(String id);

  // raw materials, recipes, stock (module 'inventory'; owner/manager write, everyone in the business reads)
  Future<List<Rec>> materials(String tenantId);
  /// [unit] is g, ml or piece and cannot change after creation.
  Future<String> saveMaterial(String tenantId, String? id, String name, String unit, num minStock, bool active);
  /// [reason]: initial, purchase (both positive) or adjust (either sign). Returns the new stock.
  Future<num> adjustStock(String materialId, num delta, String reason, String? note);
  /// Every recipe line of the business: menu_item_id, raw_material_id, qty.
  Future<List<Rec>> recipes(String tenantId);
  /// Replaces the whole recipe of one product. Empty list clears it.
  Future<void> setRecipe(String menuItemId, List<Map<String, dynamic>> lines);
  Future<List<Rec>> stockMovements(String materialId);
  // costs and purchases (owner / manager only; everyone else gets empty lists)
  /// Cost per base unit of each costed material: raw_material_id, avg_cost.
  Future<List<Rec>> materialCosts(String tenantId);
  /// [unitCost] null clears the cost.
  Future<void> setMaterialCost(String materialId, num? unitCost);
  /// lines: raw_material_id, qty (base unit), line_total. [key] makes a retry return the first purchase.
  Future<Rec> receivePurchase(String tenantId, String? supplier, String? note, List<Map<String, dynamic>> lines, String key, {String? supplierId});
  // suppliers (owner / manager only) and linking a stock item to a sold product (direct sale deduction)
  Future<List<Rec>> suppliers(String tenantId);
  Future<String> saveSupplier(String tenantId, String name);
  Future<void> linkMaterialProduct(String materialId, String? productId);
  /// Newest first, each with purchase_items (raw_material_id, qty, line_total).
  Future<List<Rec>> purchases(String tenantId);
  /// Orders still in play (not cancelled, and not both served and paid) with their lines, oldest first.
  Future<List<Rec>> openOrders(String tenantId);
  /// [key] makes a retry or double tap return the first order instead of creating a second one.
  Future<Rec> createOrder(String tenantId, String? table, String? note, List<Map<String, dynamic>> lines, String key);
  Future<void> setOrderStatus(String orderId, String status);
  Future<void> payOrder(String orderId, String method);
  /// Percent or amount discount on an unpaid order. Cashiers are capped by the owner's setting.
  Future<Rec> applyDiscount(String orderId, String kind, num value, String reason);
  /// lines: [{method: cash|card, amount}] adding up to the amount due.
  Future<void> paySplit(String orderId, List<Map<String, dynamic>> lines);
  /// Owner / manager only. [restock] puts the sold stock back and needs a full refund.
  Future<Rec> refundOrder(String orderId, num amount, String method, String reason, bool restock);
  /// Money in and out for the day: cash_in, card_in, cash_out, card_out, refund_count, discounts, tax.
  Future<Rec> reportV2(String tenantId, DateTime? day);
  /// Paid orders from the last two days that can still be refunded (newest first): id, number, due, paid_at, refunded_total, payment_method.
  Future<List<Rec>> paidOrders(String tenantId);
  /// cashier_discount_cap, tax_rate, tax_inclusive.
  Future<Rec> salesSettings(String tenantId);
  Future<void> saveSalesSettings(String tenantId, num cap, num taxRate, bool inclusive);
  /// The open cash shift, or null.
  Future<Rec?> currentShift(String tenantId);
  Future<void> openShift(String tenantId, num openingCash);
  /// Returns expected, counted and difference.
  Future<Rec> closeShift(String shiftId, num counted, String? note);
  /// [day] null means today in Cairo time (decided by the server, not the device clock).
  Future<Rec> dailyReport(String tenantId, DateTime? day);
  // customers (cashier module). Phone is unique per business.
  Future<List<Rec>> customers(String tenantId);
  /// [id] null creates. Returns the customer id.
  Future<String> saveCustomer(String tenantId, String? id, String name, String? phone, String? note);
  Future<void> setOrderCustomer(String orderId, String? customerId);
  /// orders, spent (net of refunds), points.
  Future<Rec> customerSummary(String customerId);
  /// Owner / manager only. Returns the new balance.
  Future<int> adjustLoyalty(String customerId, int delta, String reason);
  // feature switches (a missing row means ON) and store credit
  Future<Map<String, bool>> features(String tenantId);
  Future<void> setFeature(String tenantId, String code, bool on);

  // onboarding, plans shown as marketing, subscription requests (recorded; the platform admin approves by hand)
  Future<Rec?> tenantProfile(String tenantId);
  Future<void> saveOnboarding(String tenantId, String city, String phone, int branches, String tax, List<String> branchNames);
  Future<List<Rec>> myRequests(String tenantId);
  Future<void> requestUpgrade(String tenantId, String planCode, String phone, String note);
  Future<List<Rec>> subscriptionRequests();
  Future<void> decideRequest(String id, bool approve, String note);

  // tenant users and their permissions (owner only; the server enforces every permission)
  Future<List<String>> myPerms(String tenantId);
  Future<Rec> membersList(String tenantId);
  Future<String> addMember(String tenantId, String email, List<String> perms, String name);
  Future<void> setMember(String tenantId, String userId, List<String> perms, String name, bool active);
  Future<void> removeMember(String tenantId, String userId);
  Future<void> removeInvite(String tenantId, String inviteId);
  // owner-created staff accounts (email + permanent password), via the tenant-staff-admin edge function
  Future<void> createTenantStaff(String tenantId, String email, String password, String name, List<String> perms);
  Future<void> resetTenantStaffPassword(String tenantId, String userId, String password);
  Future<void> deleteTenantStaff(String tenantId, String userId);
  Future<int> claimTenantInvites();
  Future<void> applyPreset(String tenantId);
  /// kind customer (customerId) or gift_card (code + name). method cash or card. Returns account, balance.
  Future<Rec> issueCredit(String tenantId, String kind, String? customerId, String? code, String? name, num amount, String method);
  /// account (null when none), balance. Look up by customer or by gift card code.
  Future<Rec> creditBalance(String tenantId, String? customerId, String? code);
  Future<Rec> refundToCredit(String orderId, num amount, String accountId, String reason);
  /// topup_cash, topup_card, credit_used, credit_refunded, outstanding.
  Future<Rec> reportCredit(String tenantId);
  Future<void> openTicket(String tenantId, String subject, String body);
  Future<List<Rec>> tenantTickets(String tenantId);
  Future<List<Rec>> ticketMessages(String ticketId);
  Future<void> addTicketMessage(String ticketId, String body, {required bool fromStaff, bool internal = false});

  // inventory control (owner / manager; each call also needs its feature on)
  Future<num> recordWaste(String materialId, num qty, String reason);
  /// Per material: raw_material_id, name, unit, qty, cost.
  Future<List<Rec>> wasteReport(String tenantId);
  Future<String> startStocktake(String tenantId, String key);
  Future<void> setStocktakeCount(String sessionId, String materialId, num counted);
  /// Returns {posted, adjusted, repeat}.
  Future<Rec> postStocktake(String sessionId);
  /// Newest first, each with purchase_order_items (raw_material_id, qty, est_total).
  Future<List<Rec>> purchaseOrders(String tenantId);
  Future<String> createPurchaseOrder(String tenantId, String? supplierId, String? note, List<Map<String, dynamic>> lines, String key);
  Future<void> cancelPurchaseOrder(String id);
  Future<Rec> receivePurchaseOrder(String id, {List<Map<String, dynamic>>? lines});
  Future<void> paySupplier(String tenantId, String supplierId, num amount, String? note, String key);
  /// Per supplier: supplier_id, name, purchased, paid, balance.
  Future<List<Rec>> supplierBalances(String tenantId);

  // expenses (owner / manager; needs the expenses feature on)
  /// Newest first: id, amount, category, note, spent_on, voided_at.
  Future<List<Rec>> expenses(String tenantId);
  Future<String> recordExpense(String tenantId, num amount, String category, String? note, String key);
  Future<void> voidExpense(String id);
  /// {total, count, by_category: [{category, total}]} without voided rows.
  Future<Rec> expenseReport(String tenantId);

  // modifiers (add-ons with a price; needs the modifiers feature on)
  /// Every add-on: id, name, price, active.
  Future<List<Rec>> modifiers(String tenantId);
  /// Creates (id null) or updates one add-on.
  Future<void> saveModifier(String tenantId, String? id, String name, num price, bool active);
  Future<void> deleteModifier(String id);

  // tips and table tabs (need the tips / tables features on)
  /// One tip per paid order, kept apart from the sale (never part of the order total, tax or revenue).
  Future<void> recordTip(String orderId, String method, num amount);
  /// Owner / manager: {total, cash, card, count} of tips.
  Future<Rec> tipReport(String tenantId);
  /// Pays every unpaid order of one table with one method, all or nothing. Returns {orders, paid}.
  Future<Rec> payTable(String tenantId, String table, String method);

  // bundles / combos and exchanges (need the bundles / exchanges features on)
  /// Every bundle part of the tenant: {bundle_item_id, component_item_id, qty}.
  Future<List<Rec>> bundleComponents(String tenantId);
  /// Owner / manager: replaces the parts of one bundle. Empty list makes it a normal item again.
  Future<void> setBundle(String itemId, List<Map<String, dynamic>> components);
  /// Lines of one order with how many of each were already returned: {id, name, qty, unit_price, returned}.
  Future<List<Rec>> orderLines(String orderId);
  /// Owner / manager: returns [returns] ({order_item_id, qty}), refunds their paid share, opens a linked new sale from [newLines].
  Future<Rec> exchangeOrder(String orderId, List<Map<String, dynamic>> returns, List<Map<String, dynamic>> newLines, String method, bool restock, String key);

  // staff PIN and manager approval (need the pin feature on)
  /// Sets the signed-in person's own PIN (4 to 6 digits). Only a hash is stored.
  Future<void> setMyPin(String tenantId, String pin);
  Future<bool> hasMyPin(String tenantId);
  /// Owners and managers who have a PIN: {user_id, label, role}.
  Future<List<Rec>> listApprovers(String tenantId);
  /// Asks [approverId] to approve [action] ('discount' or 'refund') on one order with their PIN.
  /// Returns {ok: true, approval} or {ok: false, reason: wrong_pin | locked | no_pin}.
  Future<Rec> requestApproval(String orderId, String action, String approverId, String pin);
  Future<Rec> applyDiscountApproved(String orderId, String kind, num value, String reason, String approval);
  Future<Rec> refundOrderApproved(String orderId, num amount, String method, String reason, bool restock, String approval);

  // offline cashier queue (needs the offline feature on)
  /// Sends one order taken offline. Same [key] again returns the same order. Stock that turned out short goes
  /// negative and is listed for review. Returns {id, number, repeat, shortfalls}.
  Future<Rec> replayOffline(String tenantId, String? table, String? note, List<Map<String, dynamic>> lines, String key, DateTime takenAt);
  /// Owner / manager: {id, order_number, material, unit, needed, had} for stock that went negative from offline orders.
  Future<List<Rec>> openShortfalls(String tenantId);
  Future<void> resolveShortfall(String id);

  // branches, transfers, batches (need the transfers / batches features on)
  /// Active branches: id, name, is_default.
  Future<List<Rec>> branches(String tenantId);
  Future<String> createBranch(String tenantId, String name);
  /// Sends [qty] of [materialId] to another branch (the same material is created there on first use). Same [key] sends once.
  Future<Rec> transferStock(String materialId, String toBranchId, num qty, String? note, String key);
  /// Adds stock as a batch with an optional expiry date.
  Future<String> addBatch(String materialId, num qty, DateTime? expiresOn, String? note);
  /// Batches left that expire within [days] (or already did): id, material, unit, qty_remaining, expires_on, expired.
  Future<List<Rec>> expiringBatches(String tenantId, int days);
  /// Takes what is left of a batch out of stock as expired wastage. Returns the quantity.
  Future<num> writeOffBatch(String batchId);

  // restaurant and cafe pack (courses, reservations, menu engineering)
  /// Puts one order line in course 1 to 5 (needs the courses feature).
  Future<void> setItemCourse(String itemId, int course);
  /// Fires the next course that has items. Returns the course now fired.
  Future<int> fireNextCourse(String orderId);
  /// Reservations from [from] on: id, name, phone, party, at, table_label, note, status.
  Future<List<Rec>> reservations(String tenantId, DateTime from);
  Future<String> createReservation(String tenantId, String name, String? phone, int party, DateTime at, String? table, String? note);
  Future<void> setReservationStatus(String id, String status);
  /// Per item: menu_item_id, name, qty, revenue, unit_cost, cost_known, margin (null when the cost is unknown).
  Future<List<Rec>> menuEngineering(String tenantId, DateTime? from, DateTime? to);
  /// Every product with its season, units and revenue in the last 90 days, and whether it is slow (no sale for 30 days).
  Future<List<Rec>> seasonReport(String tenantId);
  Future<void> setItemSeason(String itemId, String? season);
  /// Units sold per size for one product.
  Future<List<Rec>> sizeCurve(String tenantId, String itemId);
  /// Turns whole bottles (unit piece) into ml of another material (unit ml). Returns {ml, cost_per_ml, repeat}.
  Future<Rec> decantBottles(String bottleMaterial, String mlMaterial, num bottles, num mlPerBottle, String key);
  Future<List<Rec>> itemAttributes(String tenantId, String itemId);
  Future<String> holdCart(String tenantId, String label, List<Map<String, dynamic>> lines);
  Future<List<Rec>> heldCarts(String tenantId);
  /// Returns the held lines and removes the hold in one step.
  Future<List<dynamic>> recallCart(String id);
  Future<List<Rec>> supplierDeals(String tenantId);
  Future<void> saveSupplierDeal(String? id, String supplierId, String materialId, num price, DateTime? from, DateTime? to, String? note);
  Future<void> removeSupplierDeal(String id);
  /// Latest changes of material average cost, newest first.
  Future<List<Rec>> costChanges(String tenantId);
  /// An empty value removes the attribute.
  Future<void> setItemAttribute(String itemId, String key, String value);
}

/// What a failed call says when nothing is known about its result (network down, timeout, expired session).
/// The offline queue keys on this exact text.
const kNetworkDown = 'تعذر الاتصال. اتأكد من الإنترنت وحاول تاني';
