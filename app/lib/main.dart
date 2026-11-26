import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data/demo_repo.dart';
import 'data/repo.dart';
import 'data/tab_session.dart';
import 'data/supabase_repo.dart';
import 'screens/auth_gate.dart';
import 'theme.dart';

const _url = String.fromEnvironment('SUPABASE_URL');
const _anon = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const _demoUser = String.fromEnvironment('DEMO_USER');
const _demoOn = bool.fromEnvironment('DEMO');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Repo repo;
  if (_url.isNotEmpty && _anon.isNotEmpty) {
    await Supabase.initialize(url: _url, publishableKey: _anon, authOptions: FlutterAuthClientOptions(localStorage: tabSessionStorage()));
    repo = SupabaseRepo();
  } else if (_demoOn) {
    repo = DemoRepo(loginAs: _demoUser.isEmpty ? null : _demoUser);
  } else {
    // Fail closed: never silently fall back to fake data.
    runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: Scaffold(body: Center(child: Directionality(textDirection: TextDirection.rtl, child: Text('التطبيق غير مهيأ: عنوان الخادم ومفتاحه غير مضبوطين.', style: TextStyle(color: Colors.red, fontSize: 18)))))));
    return;
  }
  runApp(PlatformApp(repo: repo));
}

class PlatformApp extends StatelessWidget {
  const PlatformApp({super.key, required this.repo});
  final Repo repo;
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'منصة الإدارة',
        debugShowCheckedModeBanner: false,
        theme: Ds.theme(),
        builder: (c, w) => Directionality(
          textDirection: TextDirection.rtl,
          child: Column(children: [
            if (repo.isDemo)
              Material(color: Ds.warnSoft, child: SafeArea(bottom: false, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: const Text('وضع المعاينة: بيانات تجريبية محلية وليست النظام الفعلي ولا تعتمد على الصلاحيات الحقيقية', textAlign: TextAlign.center, style: TextStyle(color: Ds.warn, fontSize: 12, fontWeight: FontWeight.w700))))),
            Expanded(child: w!),
          ]),
        ),
        home: AuthGate(repo: repo),
      );
}
