import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../theme.dart';
import '../data/repo.dart';
import 'admin_shell.dart';
import 'tenant_home.dart';

/// Routes a signed-in user: platform staff -> owner console, everyone else -> their business.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.repo});
  final Repo repo;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Me? me;
  bool loading = true;
  bool showTenantView = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      var m = await widget.repo.currentUser();
      if (m != null && !m.isStaff) { try { await widget.repo.claimTenantInvites(); } catch (_) {} }
      if (m != null && !m.isStaff) {
        // The server decides: owner claim only succeeds for the configured, confirmed owner email.
        if (await widget.repo.claimOwner() || await widget.repo.claimInvite()) m = await widget.repo.currentUser();
      }
      me = m;
    } catch (_) {
      me = null;
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: SkelList());
    final m = me;
    if (m == null) return LoginScreen(repo: widget.repo, onDone: _load);
    Future<void> out() async {
      await widget.repo.signOut();
      showTenantView = false;
      _load();
    }

    if (!m.isStaff && m.status != 'approved') {
      return PendingScreen(repo: widget.repo, me: m, rejected: m.status == 'rejected', onRefresh: _load, onSignOut: out);
    }
    if (m.isStaff && !showTenantView) {
      return AdminShell(repo: widget.repo, me: m, onSignOut: out, onTenantView: () => setState(() => showTenantView = true));
    }
    return TenantHome(repo: widget.repo, me: m, onSignOut: out, onBack: m.isStaff ? () => setState(() => showTenantView = false) : null);
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.repo, required this.onDone});
  final Repo repo;
  final VoidCallback onDone;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController(), pass = TextEditingController(), name = TextEditingController();
  bool signup = false, busy = false;
  String? err;

  Future<void> _go() async {
    setState(() { busy = true; err = null; });
    try {
      if (signup) {
        await widget.repo.signUp(email.text.trim(), pass.text, name.text.trim());
      } else {
        await widget.repo.signIn(email.text.trim(), pass.text);
      }
      widget.onDone();
      if (signup && mounted) setState(() => err = 'تم إنشاء الحساب. لو لم يفتح تلقائيا سجل الدخول بعد التأكد من البريد.');
    } catch (e) {
      setState(() => err = 'تعذر الدخول. راجع البريد وكلمة المرور.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Ds.ink,
        body: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: LoginArt())),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Reveal(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Container(width: 46, height: 46, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15)), child: const Icon(Icons.local_cafe_rounded, color: Ds.primary, size: 26)),
                      const SizedBox(width: 12),
                      const Text('إدارة المنصة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white)),
                    ]),
                    const SizedBox(height: 22),
                    const Text('شغّل مطعمك أو كافيهك من مكان واحد', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: Colors.white, height: 1.4)),
                    const SizedBox(height: 6),
                    const Text('الطلبات والكاشير والمخزون', style: TextStyle(color: Color(0xFFB5B9D6), height: 1.6, fontSize: 15)),
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(28), boxShadow: Ds.e2),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(signup ? 'إنشاء حساب' : 'تسجيل الدخول', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                        if (widget.repo.isDemo) const Padding(padding: EdgeInsets.only(top: 8), child: Notice('وضع المعاينة: بيانات تجريبية بدون سيرفر', kind: 'warn')),
                        const SizedBox(height: 16),
                        if (signup) ...[TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم', prefixIcon: Icon(Icons.person_outline))), const SizedBox(height: 12)],
                        TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'البريد الإلكتروني', prefixIcon: Icon(Icons.mail_outline))),
                        const SizedBox(height: 12),
                        TextField(controller: pass, obscureText: true, onSubmitted: (_) => _go(), decoration: const InputDecoration(labelText: 'كلمة المرور', prefixIcon: Icon(Icons.lock_outline))),
                        if (err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(err!, kind: err!.startsWith('تم') ? 'success' : 'danger')),
                        const SizedBox(height: 20),
                        FilledButton(onPressed: busy ? null : _go, style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: Ds.primary), child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(signup ? 'إنشاء الحساب' : 'دخول')),
                        TextButton(onPressed: () => setState(() => signup = !signup), child: Text(signup ? 'عندي حساب' : 'حساب جديد')),
                      ]),
                    ),
                  ])),
                ),
              ),
            ),
          ),
        ]),
      );
}

/// Shown to a new account until the platform owner approves it (or after a block).
class PendingScreen extends StatefulWidget {
  const PendingScreen({super.key, required this.repo, required this.me, required this.rejected, required this.onRefresh, required this.onSignOut});
  final Repo repo;
  final Me me;
  final bool rejected;
  final VoidCallback onRefresh, onSignOut;
  @override
  State<PendingScreen> createState() => _PendingScreenState();
}

class _PendingScreenState extends State<PendingScreen> {
  StreamSubscription<void>? sub;
  @override
  void initState() {
    super.initState();
    // The moment the owner decides, this screen updates by itself.
    sub = widget.repo.changes(['profiles']).listen((_) => widget.onRefresh());
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('حسابك'), actions: [IconButton(onPressed: widget.onSignOut, icon: const Icon(Icons.logout), tooltip: 'خروج')]),
        body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Card(margin: const EdgeInsets.all(24), child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(widget.rejected ? Icons.block : Icons.hourglass_top, size: 44, color: widget.rejected ? Ds.danger : Ds.warn),
          const SizedBox(height: 12),
          Text(widget.rejected ? 'تعذر تفعيل هذا الحساب' : 'حسابك بانتظار التفعيل', style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(widget.rejected ? 'تواصل مع إدارة المنصة.' : 'تمت إضافة طلبك لإدارة المنصة. ستفتح لك الصفحة تلقائيا بمجرد التفعيل، بدون أي رسالة بريد.', textAlign: TextAlign.center, style: const TextStyle(color: Ds.muted)),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: widget.onRefresh, child: const Text('تحديث')),
        ])))))
      );
}
