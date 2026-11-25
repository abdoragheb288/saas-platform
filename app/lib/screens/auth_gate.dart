import 'package:material_ui/material_ui.dart';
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
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final m = me;
    if (m == null) return LoginScreen(repo: widget.repo, onDone: _load);
    Future<void> out() async {
      await widget.repo.signOut();
      showTenantView = false;
      _load();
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
    } catch (e) {
      setState(() => err = 'تعذر الدخول. راجع البريد وكلمة المرور.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(signup ? 'إنشاء حساب' : 'تسجيل الدخول', style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
                  if (widget.repo.isDemo) const Padding(padding: EdgeInsets.only(top: 8), child: Text('وضع المعاينة: بيانات تجريبية بدون سيرفر', textAlign: TextAlign.center, style: TextStyle(color: Colors.orange))),
                  const SizedBox(height: 20),
                  if (signup) ...[TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم', border: OutlineInputBorder())), const SizedBox(height: 12)],
                  TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'البريد الإلكتروني', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: pass, obscureText: true, onSubmitted: (_) => _go(), decoration: const InputDecoration(labelText: 'كلمة المرور', border: OutlineInputBorder())),
                  if (err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(err!, style: const TextStyle(color: Colors.red))),
                  const SizedBox(height: 20),
                  FilledButton(onPressed: busy ? null : _go, child: Text(signup ? 'إنشاء الحساب' : 'دخول')),
                  TextButton(onPressed: () => setState(() => signup = !signup), child: Text(signup ? 'عندي حساب' : 'حساب جديد')),
                ]),
              ),
            ),
          ),
        ),
      );
}
