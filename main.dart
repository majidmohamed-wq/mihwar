import 'package:flutter/material.dart';
import 'common.dart';
import 'db.dart';
import 'roster.dart';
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
  final code = TextEditingController();
  final ip = TextEditingController();
  final filter = TextEditingController();
  final freeName = TextEditingController();
  bool busy = false;
  bool manualIp = false;
  String? msg;
  String? host;
  String? codeN;
  String cls = '';
  bool free = false;
  List<Map<String, dynamic>>? names;

  Future<void> search() async {
    final c = normCode(code.text);
    if (c.length < 5) {
      setState(() => msg = 'أدخل كود القسم (مثال: MIH-7K24)');
      return;
    }
    setState(() {
      busy = true;
      msg = null;
    });
    final typed = ip.text.trim();
    final h = (manualIp && typed.isNotEmpty) ? typed : await StudentClient.discover(c);
    if (h == null) {
      if (!mounted) return;
      setState(() {
        busy = false;
        manualIp = true;
        msg = 'لم يُعثر على هاتف الأستاذ تلقائياً. تأكد أنك على الشبكة نفسها، أو اكتب العنوان الظاهر عند الأستاذ.';
      });
      return;
    }
    try {
      final r = await StudentClient.fetchRoster(h, c);
      if (!mounted) return;
      if (r['t'] != 'roster') {
        setState(() {
          busy = false;
          msg = '${r['msg'] ?? 'تعذر الاتصال'}';
        });
        return;
      }
      setState(() {
        busy = false;
        host = h;
        codeN = c;
        cls = '${r['className']}';
        free = r['free'] == true;
        names = [for (final e in (r['names'] as List)) Map<String, dynamic>.from(e as Map)];
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        manualIp = true;
        msg = 'تعذر الاتصال بهاتف الأستاذ. تأكد من الشبكة والعنوان.';
      });
    }
  }

  Future<void> pick(String name) async {
    final cid = await StudentClient.loadCid();
    final c = StudentClient(ip: host!, code: codeN!, name: name, cid: cid);
    c.connect();
    if (!mounted) return;
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => StudentSession(client: c)));
  }

  Widget _codeStep() => ListView(padding: const EdgeInsets.all(20), children: [
        const Text('اكتب كود القسم الذي أعطاك إياه الأستاذ', style: TextStyle(fontSize: 18)),
        const SizedBox(height: 12),
        TextField(
            controller: code,
            textDirection: TextDirection.ltr,
            textCapitalization: TextCapitalization.characters,
            style: const TextStyle(fontSize: 24, letterSpacing: 2),
            decoration: const InputDecoration(
                hintText: 'MIH-XXXX', border: OutlineInputBorder())),
        if (manualIp) ...[
          const SizedBox(height: 12),
          TextField(
              controller: ip,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                  labelText: 'عنوان هاتف الأستاذ', border: OutlineInputBorder())),
        ],
        if (msg != null)
          Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(msg!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 16),
        SizedBox(
            height: 52,
            child: FilledButton(
                onPressed: busy ? null : search,
                child: Text(busy ? 'جارٍ البحث...' : 'بحث عن القسم'))),
      ]);

  Widget _nameStep() {
    final q = normName(filter.text);
    final list = [
      for (final e in names!)
        if (q.isEmpty || normName('${e['n']}').contains(q)) e
    ];
    return Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(free ? 'اكتب اسمك' : 'اختر اسمك من اللائحة',
              style: const TextStyle(fontSize: 20))),
      if (free)
        Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              TextField(
                  controller: freeName,
                  decoration: const InputDecoration(
                      labelText: 'الاسم الكامل', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                      onPressed: () {
                        if (freeName.text.trim().isNotEmpty) pick(freeName.text.trim());
                      },
                      child: const Text('دخول'))),
            ]))
      else ...[
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
                controller: filter,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'بحث عن اسمك',
                    border: OutlineInputBorder()))),
        Expanded(
          child: ListView(children: [
            for (final e in list)
              ListTile(
                leading: const Icon(Icons.person),
                title: Text('${e['n']}', style: const TextStyle(fontSize: 18)),
                subtitle: e['taken'] == true ? const Text('هذا الاسم متصل بجهاز آخر') : null,
                onTap: () async {
                  final ok = await confirm(context, 'هل أنت ${e['n']}؟');
                  if (ok) pick('${e['n']}');
                },
              ),
          ]),
        ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(names == null ? 'الدخول إلى القسم' : cls)),
        body: names == null ? _codeStep() : _nameStep(),
      );
}

class ZoomView extends StatelessWidget {
  const ZoomView({super.key, required this.url, required this.title});
  final String url, title;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: Text(title)),
        body: InteractiveViewer(
            minScale: 0.5, maxScale: 8, child: Center(child: Image.network(url))),
      );
}

class StudentSession extends StatefulWidget {
  const StudentSession({super.key, required this.client});
  final StudentClient client;
  @override
  State<StudentSession> createState() => _StudentSessionState();
}

class _StudentSessionState extends State<StudentSession> with WidgetsBindingObserver {
  final ctrls = <String, TextEditingController>{};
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

  Widget _support(Map sup, double h) {
    final title = '${sup['title'] ?? ''}';
    Widget body;
    if (sup['kind'] == 'image') {
      final url = '${c.base}${sup['url']}';
      body = GestureDetector(
        onTap: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => ZoomView(url: url, title: title))),
        child: Image.network(url,
            key: ValueKey(url),
            fit: BoxFit.contain,
            loadingBuilder: (ctx, child, p) =>
                p == null ? child : const Center(child: CircularProgressIndicator()),
            errorBuilder: (ctx, e, s) => const Center(child: Text('تعذر تحميل الدعامة'))),
      );
    } else {
      body = SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Text('${sup['text'] ?? ''}', style: const TextStyle(fontSize: 18, height: 1.6)));
    }
    return Container(
      height: h,
      width: double.infinity,
      color: Colors.black12,
      child: Column(children: [
        if (title.isNotEmpty)
          Padding(
              padding: const EdgeInsets.all(6),
              child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))),
        Expanded(child: body),
        if (sup['kind'] == 'image')
          const Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: Text('اضغط على الصورة للتكبير', style: TextStyle(fontSize: 12))),
      ]),
    );
  }

  Widget _content(Map<String, dynamic> st) {
    final qid = '${st['qid']}';
    final ctl = ctrls.putIfAbsent(qid, () => TextEditingController(text: c.myAnswers[qid] ?? ''));
    final sent = c.myAnswers.containsKey(qid);
    final open = st['phase'] == 'open';
    final shown = (st['shown'] as List? ?? []);
    final note = '${st['note'] ?? ''}';
    final stage = '${st['stage'] ?? ''}';
    return ListView(padding: const EdgeInsets.all(16), children: [
      if ('${st['question']}'.isNotEmpty) ...[
        if (stage.isNotEmpty)
          Align(alignment: AlignmentDirectional.centerStart, child: Chip(label: Text(stage))),
        Text('${st['question']}', style: const TextStyle(fontSize: 22)),
        if (note.isNotEmpty)
          Card(child: ListTile(leading: const Icon(Icons.info_outline), title: Text(note))),
        const SizedBox(height: 12),
        if (open) ...[
          TextField(
              controller: ctl,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                  labelText: 'إجابتك', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          FilledButton(
              onPressed: () => c.submitAnswer(ctl.text),
              child: Text(sent ? 'تعديل الإجابة' : 'إرسال')),
          if (sent) const Padding(padding: EdgeInsets.only(top: 6), child: Text('تم إرسال إجابتك ✓')),
        ] else
          const Text('باب الإجابة مغلق حالياً'),
        if (c.notice != null)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(c.notice!, style: const TextStyle(color: Colors.red))),
      ] else
        const Text('بانتظار السؤال الأول...'),
      if (shown.isNotEmpty) ...[
        const Divider(height: 28),
        const Text('إجابات اختارها الأستاذ:'),
        for (final a in shown)
          Card(child: ListTile(title: Text('${a['t']}'), subtitle: Text('${a['n']}'))),
      ],
      if (st['summary'] != null) ...[
        const Divider(height: 28),
        const Text('الخلاصة النهائية:', style: TextStyle(fontWeight: FontWeight.bold)),
        Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text('${st['summary']}', style: const TextStyle(fontSize: 18)))),
      ],
    ]);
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
            final sup = st['support'] as Map?;
            body = Column(children: [
              if (!c.connected)
                const Material(
                    color: Colors.amber,
                    child: ListTile(dense: true, title: Text('انقطع الاتصال... تتم إعادة المحاولة'))),
              if (sup != null) _support(sup, MediaQuery.of(context).size.height * 0.34),
              Expanded(child: _content(st)),
            ]);
          }
          return Scaffold(
              appBar: AppBar(title: Text(st['title'] != null ? '${st['title']}' : 'مِحور')),
              body: body);
        },
      );
}
