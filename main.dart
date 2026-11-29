import 'package:flutter/material.dart';
import 'db.dart';
import 'student_client.dart';
import 'teacher.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Db.i.init();
  runApp(const MihwarApp());
}

class MihwarApp extends StatelessWidget {
  const MihwarApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'مِحور',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: const Color(0xFF1B6B5A), useMaterial3: true),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: const RoleScreen(),
      );
}

class RoleScreen extends StatelessWidget {
  const RoleScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Text('مِحور', style: TextStyle(fontSize: 52, fontWeight: FontWeight.bold)),
              const Text('MIHWAR', style: TextStyle(fontSize: 18, letterSpacing: 6)),
              const SizedBox(height: 48),
              SizedBox(
                width: double.infinity,
                height: 64,
                child: FilledButton.icon(
                  icon: const Icon(Icons.school),
                  label: const Text('أنا أستاذ', style: TextStyle(fontSize: 20)),
                  onPressed: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => const TeacherGate())),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 64,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.person),
                  label: const Text('أنا متعلم', style: TextStyle(fontSize: 20)),
                  onPressed: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => const JoinScreen())),
                ),
              ),
            ]),
          ),
        ),
      );
}

// ===================== المتعلم =====================
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key});
  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final ip = TextEditingController(text: '192.168.43.1');
  final code = TextEditingController();
  final name = TextEditingController();

  Future<void> join() async {
    if (code.text.trim().isEmpty || name.text.trim().isEmpty || ip.text.trim().isEmpty) return;
    final cid = await StudentClient.loadCid();
    final c = StudentClient(
        ip: ip.text.trim(), code: code.text.trim(), name: name.text.trim(), cid: cid);
    c.connect();
    if (!mounted) return;
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => StudentSession(client: c)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الدخول إلى الحصة')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ListView(children: [
            TextField(
                controller: name,
                decoration: const InputDecoration(
                    labelText: 'اسمك الكامل (كما في لائحة القسم)',
                    border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(
                controller: code,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'رمز الحصة', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(
                controller: ip,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                    labelText: 'عنوان هاتف الأستاذ', border: OutlineInputBorder())),
            const SizedBox(height: 20),
            SizedBox(
                height: 52,
                child: FilledButton(onPressed: join, child: const Text('دخول'))),
          ]),
        ),
      );
}

class StudentSession extends StatefulWidget {
  const StudentSession({super.key, required this.client});
  final StudentClient client;
  @override
  State<StudentSession> createState() => _StudentSessionState();
}

class _StudentSessionState extends State<StudentSession> with WidgetsBindingObserver {
  final ans = TextEditingController();
  StudentClient get c => widget.client;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    c.setForeground(st == AppLifecycleState.resumed);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          final st = c.state;
          Widget body;
          if (c.error != null) {
            body = Center(child: Text(c.error!, style: const TextStyle(fontSize: 20)));
          } else if (c.approval == 'rejected') {
            body = const Center(child: Text('لم يقبل الأستاذ طلب انضمامك'));
          } else if (c.approval != 'accepted') {
            body = Center(
                child: Text(c.connected
                    ? 'بانتظار موافقة الأستاذ...'
                    : 'جارٍ الاتصال بهاتف الأستاذ...'));
          } else {
            final qid = '${st['qid']}';
            final done = c.answeredQ.contains(qid);
            final open = st['phase'] == 'open';
            body = ListView(padding: const EdgeInsets.all(16), children: [
              if (!c.connected)
                const Card(child: ListTile(title: Text('انقطع الاتصال... تتم إعادة المحاولة'))),
              if ('${st['question']}'.isNotEmpty) ...[
                Text('${st['question']}', style: const TextStyle(fontSize: 22)),
                const SizedBox(height: 12),
                if (done)
                  const Text('تم إرسال إجابتك ✓')
                else if (open) ...[
                  TextField(
                      controller: ans,
                      minLines: 3,
                      maxLines: 6,
                      decoration: const InputDecoration(
                          labelText: 'إجابتك', border: OutlineInputBorder())),
                  const SizedBox(height: 8),
                  FilledButton(
                      onPressed: () {
                        c.submitAnswer(ans.text);
                        ans.clear();
                      },
                      child: const Text('إرسال')),
                ] else
                  const Text('باب الإجابة مغلق حالياً'),
              ] else
                const Text('بانتظار السؤال الأول...'),
              if ((st['shown'] as List? ?? []).isNotEmpty) ...[
                const Divider(height: 28),
                const Text('إجابات اختارها الأستاذ:'),
                for (final t in st['shown'] as List) Card(child: ListTile(title: Text('$t'))),
              ],
              if (st['summary'] != null) ...[
                const Divider(height: 28),
                const Text('الخلاصة:', style: TextStyle(fontWeight: FontWeight.bold)),
                Card(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text('${st['summary']}', style: const TextStyle(fontSize: 18)))),
              ],
            ]);
          }
          return Scaffold(
              appBar: AppBar(title: Text(st['title'] != null ? '${st['title']}' : 'مِحور')),
              body: body);
        },
      );
}
