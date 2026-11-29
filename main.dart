import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'server.dart';
import 'student_client.dart';

void main() => runApp(const MihwarApp());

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

String hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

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
                      context, MaterialPageRoute(builder: (_) => const TeacherSetup())),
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

// ===================== الأستاذ =====================
class TeacherSetup extends StatefulWidget {
  const TeacherSetup({super.key});
  @override
  State<TeacherSetup> createState() => _TeacherSetupState();
}

class _TeacherSetupState extends State<TeacherSetup> {
  final title = TextEditingController();
  bool busy = false;

  Future<void> start() async {
    setState(() => busy = true);
    final s = ClassroomServer();
    try {
      await s.start(title.text.trim().isEmpty ? 'حصة جديدة' : title.text.trim());
      if (!mounted) return;
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => TeacherSession(server: s)));
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر تشغيل الخادم: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('إنشاء حصة')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            TextField(
                controller: title,
                decoration: const InputDecoration(
                    labelText: 'عنوان الدرس', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            const Text(
                'فعّل نقطة اتصال (Hotspot) من هاتفك أو اتصل بشبكة Wi-Fi مشتركة مع المتعلمين، ثم ابدأ الحصة.'),
            const SizedBox(height: 20),
            SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                    onPressed: busy ? null : start, child: const Text('بدء الحصة'))),
          ]),
        ),
      );
}

class TeacherSession extends StatefulWidget {
  const TeacherSession({super.key, required this.server});
  final ClassroomServer server;
  @override
  State<TeacherSession> createState() => _TeacherSessionState();
}

class _TeacherSessionState extends State<TeacherSession> {
  final q = TextEditingController();
  final sum = TextEditingController();
  ClassroomServer get s => widget.server;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
  }

  @override
  void dispose() {
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: s,
        builder: (context, _) {
          final acc = s.participants.values.where((p) => p.approval == 'accepted').toList();
          final off = acc.where((p) => p.link == 'offline').length;
          return DefaultTabController(
            length: 4,
            child: Scaffold(
              appBar: AppBar(
                title: Text(s.title),
                actions: [
                  IconButton(
                      icon: const Icon(Icons.stop_circle_outlined),
                      tooltip: 'إنهاء الحصة',
                      onPressed: () async {
                        await s.stop();
                        if (context.mounted) Navigator.pop(context);
                      })
                ],
                bottom: const TabBar(isScrollable: true, tabs: [
                  Tab(text: 'المشاركون'),
                  Tab(text: 'السؤال والإجابات'),
                  Tab(text: 'الخلاصة'),
                  Tab(text: 'الإشعارات'),
                ]),
              ),
              body: Column(children: [
                Container(
                  width: double.infinity,
                  color: Theme.of(context).colorScheme.primaryContainer,
                  padding: const EdgeInsets.all(12),
                  child: Column(children: [
                    Text('رمز الحصة: ${s.code}',
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                    Text('عنوان الخادم: ${s.ips.isEmpty ? "غير متاح" : s.ips.join(" ، ")}',
                        textDirection: TextDirection.ltr),
                    Text('متصلون: ${acc.length - off}   غير متصلين: $off'),
                  ]),
                ),
                Expanded(
                  child: TabBarView(children: [
                    // المشاركون
                    ListView(children: [
                      for (final p in s.participants.values)
                        ListTile(
                          leading: const Icon(Icons.person),
                          title: Text(p.name),
                          subtitle: Text(p.approval == 'pending'
                              ? 'بانتظار القبول'
                              : p.approval == 'rejected'
                                  ? 'مرفوض'
                                  : {
                                      'online': 'متصل',
                                      'background': 'في الخلفية',
                                      'offline': 'غير متصل'
                                    }[p.link]!),
                          trailing: p.approval == 'pending'
                              ? Row(mainAxisSize: MainAxisSize.min, children: [
                                  IconButton(
                                      icon: const Icon(Icons.check_circle, color: Colors.green),
                                      onPressed: () => s.accept(p.id)),
                                  IconButton(
                                      icon: const Icon(Icons.cancel, color: Colors.red),
                                      onPressed: () => s.reject(p.id)),
                                ])
                              : null,
                        ),
                    ]),
                    // السؤال والإجابات
                    ListView(padding: const EdgeInsets.all(12), children: [
                      TextField(
                          controller: q,
                          minLines: 2,
                          maxLines: 5,
                          decoration: const InputDecoration(
                              labelText: 'نص السؤال', border: OutlineInputBorder())),
                      const SizedBox(height: 8),
                      FilledButton(
                          onPressed: () {
                            if (q.text.trim().isNotEmpty) s.setQuestion(q.text.trim());
                          },
                          child: const Text('عرض السؤال للمتعلمين')),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, children: [
                        for (final e in {'open': 'فتح الإجابة', 'paused': 'تعليق', 'closed': 'إغلاق'}.entries)
                          ChoiceChip(
                              label: Text(e.value),
                              selected: s.phase == e.key,
                              onSelected: (_) => s.setPhase(e.key)),
                      ]),
                      const Divider(height: 28),
                      Text('إجابات السؤال الحالي (${s.currentAnswers.length})'),
                      for (final a in s.currentAnswers)
                        Card(
                          child: SwitchListTile(
                            title: Text(a.text),
                            subtitle: Text('${a.name} • ${hm(a.at)}'),
                            value: a.shown,
                            onChanged: (_) => s.toggleShow(a.id),
                          ),
                        ),
                    ]),
                    // الخلاصة
                    ListView(padding: const EdgeInsets.all(12), children: [
                      TextField(
                          controller: sum,
                          minLines: 6,
                          maxLines: 12,
                          decoration: const InputDecoration(
                              labelText: 'نص الخلاصة', border: OutlineInputBorder())),
                      const SizedBox(height: 8),
                      FilledButton(
                          onPressed: () => s.publishSummary(sum.text),
                          child: const Text('اعتماد الخلاصة وعرضها')),
                      if (s.summary != null)
                        TextButton(
                            onPressed: () => s.publishSummary(''),
                            child: const Text('إخفاء الخلاصة')),
                    ]),
                    // الإشعارات
                    ListView(children: [
                      for (final e in s.events)
                        ListTile(dense: true, title: Text(e.text), trailing: Text(hm(e.at))),
                    ]),
                  ]),
                ),
              ]),
            ),
          );
        },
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
                    labelText: 'اسمك', border: OutlineInputBorder())),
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
