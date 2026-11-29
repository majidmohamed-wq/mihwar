import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'common.dart';
import 'db.dart';
import 'roster.dart';
import 'server.dart';

// ===================== الدخول والحساب =====================
class TeacherGate extends StatelessWidget {
  const TeacherGate({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: Db.i.hasTeacher(),
        builder: (c, s) {
          if (!s.hasData) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          return AuthScreen(register: !s.data!);
        },
      );
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.register});
  final bool register;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final email = TextEditingController();
  final name = TextEditingController();
  final pw = TextEditingController();
  final pw2 = TextEditingController();
  String? err;
  bool busy = false;

  Future<void> submit() async {
    final e = email.text.trim();
    if (!e.contains('@') || !e.contains('.')) {
      setState(() => err = 'أدخل بريداً إلكترونياً صحيحاً');
      return;
    }
    if (pw.text.length < 6) {
      setState(() => err = 'كلمة المرور 6 أحرف على الأقل');
      return;
    }
    if (widget.register && pw.text != pw2.text) {
      setState(() => err = 'كلمتا المرور غير متطابقتين');
      return;
    }
    setState(() {
      busy = true;
      err = null;
    });
    if (widget.register) await Db.i.register(e, name.text, pw.text);
    final who = await Db.i.login(e, pw.text);
    if (!mounted) return;
    if (who == null) {
      setState(() {
        busy = false;
        err = 'البريد أو كلمة المرور غير صحيحة';
      });
      return;
    }
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => TeacherHome(who: who)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.register ? 'إنشاء حساب الأستاذ' : 'دخول الأستاذ')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          if (widget.register) ...[
            TextField(
                controller: name,
                decoration: const InputDecoration(
                    labelText: 'الاسم (اختياري)', border: OutlineInputBorder())),
            const SizedBox(height: 12),
          ],
          TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني أو الأكاديمي',
                  border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(
              controller: pw,
              obscureText: true,
              decoration: const InputDecoration(
                  labelText: 'كلمة المرور', border: OutlineInputBorder())),
          if (widget.register) ...[
            const SizedBox(height: 12),
            TextField(
                controller: pw2,
                obscureText: true,
                decoration: const InputDecoration(
                    labelText: 'تأكيد كلمة المرور', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            const Text(
                'الحساب محفوظ على هذا الهاتف فقط، ولا يمكن استرجاع كلمة المرور إذا نُسيت. احفظها جيداً.',
                style: TextStyle(fontSize: 13)),
          ],
          if (err != null)
            Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(err!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 16),
          SizedBox(
              height: 52,
              child: FilledButton(
                  onPressed: busy ? null : submit,
                  child: Text(widget.register ? 'إنشاء الحساب' : 'دخول'))),
        ]),
      );
}

// ===================== الرئيسية =====================
class TeacherHome extends StatelessWidget {
  const TeacherHome({super.key, required this.who});
  final String who;

  Widget _tile(BuildContext context, IconData icon, String title, String sub, Widget page) =>
      Card(
        child: ListTile(
          contentPadding: const EdgeInsets.all(16),
          leading: Icon(icon, size: 36),
          title: Text(title, style: const TextStyle(fontSize: 20)),
          subtitle: Text(sub),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('مرحباً، $who'),
          actions: [
            IconButton(
                icon: const Icon(Icons.logout),
                tooltip: 'تسجيل الخروج',
                onPressed: () => Navigator.popUntil(context, (r) => r.isFirst)),
          ],
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _tile(context, Icons.play_circle_fill, 'بدء حصة',
              'اختر القسم والمادة والمستوى والدرس', const StartSession()),
          _tile(context, Icons.groups, 'الأقسام والمتعلمون',
              'إنشاء الأقسام واستيراد اللوائح من Excel', const ClassesScreen()),
          _tile(context, Icons.menu_book, 'الدروس',
              'التاريخ والجغرافيا حسب كل مستوى', const CurriculumScreen()),
        ]),
      );
}

// ===================== الأقسام =====================
class ClassesScreen extends StatefulWidget {
  const ClassesScreen({super.key});
  @override
  State<ClassesScreen> createState() => _ClassesScreenState();
}

class _ClassesScreenState extends State<ClassesScreen> {
  List<DbRow> items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await Db.i.classes();
    if (mounted) setState(() => items = r);
  }

  Future<void> _add() async {
    final nameC = TextEditingController();
    String level = levels[0];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('قسم جديد'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: nameC,
                decoration: const InputDecoration(labelText: 'اسم القسم')),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: level,
              items: [for (final l in levels) DropdownMenuItem(value: l, child: Text(l))],
              onChanged: (v) => set(() => level = v!),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok == true && nameC.text.trim().isNotEmpty) {
      await Db.i.addClass(nameC.text.trim(), level);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الأقسام')),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: _add, icon: const Icon(Icons.add), label: const Text('قسم جديد')),
        body: items.isEmpty
            ? const Center(child: Text('لا توجد أقسام بعد'))
            : ListView(children: [
                for (final k in items)
                  ListTile(
                    leading: const Icon(Icons.groups),
                    title: Text('${k['name']}'),
                    subtitle: Text('${k['level']} • ${k['n']} متعلم'),
                    onTap: () async {
                      await Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  ClassDetail(id: k['id'] as int, name: '${k['name']}')));
                      _load();
                    },
                  ),
              ]),
      );
}

class ClassDetail extends StatefulWidget {
  const ClassDetail({super.key, required this.id, required this.name});
  final int id;
  final String name;
  @override
  State<ClassDetail> createState() => _ClassDetailState();
}

class _ClassDetailState extends State<ClassDetail> {
  List<DbRow> students = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await Db.i.students(widget.id);
    if (mounted) setState(() => students = r);
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _addOne() async {
    final n = await askText(context, 'إضافة متعلم', 'الاسم الكامل');
    if (n == null) return;
    await Db.i.addStudents(widget.id, [n]);
    _load();
  }

  Future<void> _import() async {
    try {
      final res = await FilePicker.platform.pickFiles(
          type: FileType.custom, allowedExtensions: ['xlsx', 'csv', 'txt'], withData: true);
      if (res == null) return;
      final f = res.files.single;
      if (f.bytes == null) {
        _snack('تعذر قراءة الملف');
        return;
      }
      final names = parseRosterBytes(f.bytes!, f.name);
      final existing = students.map((s) => normName('${s['name']}')).toSet();
      final fresh = names.where((n) => !existing.contains(normName(n))).toList();
      if (fresh.isEmpty) {
        _snack('لم يُعثر على أسماء جديدة في الملف');
        return;
      }
      if (!mounted) return;
      final preview = fresh.take(5).join('\n');
      final ok = await confirm(context,
          'سيتم إضافة ${fresh.length} متعلم، منهم:\n$preview${fresh.length > 5 ? '\n...' : ''}');
      if (!ok) return;
      await Db.i.addStudents(widget.id, fresh);
      _load();
      _snack('تمت إضافة ${fresh.length} متعلم');
    } catch (e) {
      _snack('تعذر استيراد الملف. استعمل xlsx أو csv، واجعل الأسماء في عمود واحد.');
    }
  }

  Future<void> _deleteClass() async {
    if (!await confirm(context, 'حذف القسم ${widget.name} وكل متعلميه؟')) return;
    await Db.i.deleteClass(widget.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.name), actions: [
          IconButton(
              icon: const Icon(Icons.upload_file), tooltip: 'استيراد من Excel', onPressed: _import),
          IconButton(icon: const Icon(Icons.person_add), tooltip: 'إضافة متعلم', onPressed: _addOne),
          IconButton(icon: const Icon(Icons.delete), tooltip: 'حذف القسم', onPressed: _deleteClass),
        ]),
        body: students.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                    child: Text(
                        'لا يوجد متعلمون. استورد لائحة من Excel (عمود واحد للاسم الكامل) أو أضفهم يدوياً.',
                        textAlign: TextAlign.center)))
            : ListView(children: [
                Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('عدد المتعلمين: ${students.length}')),
                for (final s in students)
                  ListTile(
                    leading: const Icon(Icons.person),
                    title: Text('${s['name']}'),
                    trailing: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () async {
                          if (await confirm(context, 'حذف ${s['name']}؟')) {
                            await Db.i.deleteStudent(s['id'] as int);
                            _load();
                          }
                        }),
                  ),
              ]),
      );
}

// ===================== الدروس =====================
class CurriculumScreen extends StatelessWidget {
  const CurriculumScreen({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: subjects.length,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('الدروس'),
            bottom: TabBar(tabs: [for (final s in subjects) Tab(text: s)]),
          ),
          body: TabBarView(children: [
            for (final s in subjects)
              ListView(children: [
                for (final l in levels) LevelLessons(subject: s, level: l),
              ]),
          ]),
        ),
      );
}

class LevelLessons extends StatefulWidget {
  const LevelLessons({super.key, required this.subject, required this.level});
  final String subject, level;
  @override
  State<LevelLessons> createState() => _LevelLessonsState();
}

class _LevelLessonsState extends State<LevelLessons> {
  List<DbRow> items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await Db.i.lessons(widget.subject, widget.level);
    if (mounted) setState(() => items = r);
  }

  Future<void> _add() async {
    final t = await askText(context, 'درس جديد (${widget.level})', 'عنوان الدرس');
    if (t == null) return;
    await Db.i.addLesson(widget.subject, widget.level, t);
    _load();
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
        title: Text(widget.level),
        subtitle: Text('${items.length} درس'),
        children: [
          for (final l in items)
            ListTile(
              title: Text('${l['title']}'),
              trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await confirm(context, 'حذف الدرس ${l['title']}؟')) {
                      await Db.i.deleteLesson(l['id'] as int);
                      _load();
                    }
                  }),
            ),
          ListTile(
              leading: const Icon(Icons.add), title: const Text('إضافة درس'), onTap: _add),
        ],
      );
}

// ===================== بدء حصة =====================
class StartSession extends StatefulWidget {
  const StartSession({super.key});
  @override
  State<StartSession> createState() => _StartSessionState();
}

class _StartSessionState extends State<StartSession> {
  List<DbRow> classes = [];
  DbRow? cls;
  String subject = subjects[0];
  String level = levels[0];
  List<DbRow> lessons = [];
  String? lessonTitle;
  final custom = TextEditingController();
  bool busy = false;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final r = await Db.i.classes();
    if (r.isNotEmpty) {
      cls = r.first;
      level = '${r.first['level']}';
    }
    classes = r;
    await _loadLessons();
    loaded = true;
    if (mounted) setState(() {});
  }

  Future<void> _loadLessons() async {
    final r = await Db.i.lessons(subject, level);
    lessons = r;
    lessonTitle = null;
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    if (cls == null) return;
    setState(() => busy = true);
    final names = [
      for (final s in await Db.i.students(cls!['id'] as int)) '${s['name']}'
    ];
    final typed = custom.text.trim();
    final title = lessonTitle ?? (typed.isEmpty ? '$subject - $level' : typed);
    final srv = ClassroomServer();
    try {
      await srv.start(title,
          className: '${cls!['name']}', subject: subject, roster: names);
      if (!mounted) return;
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => TeacherSession(server: srv)));
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر تشغيل الخادم: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (classes.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('بدء حصة')),
        body: const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
                child: Text('أنشئ قسماً أولاً من «الأقسام والمتعلمون» ثم عد لبدء الحصة.',
                    textAlign: TextAlign.center))),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('بدء حصة')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<int>(
          value: cls!['id'] as int,
          decoration: const InputDecoration(labelText: 'القسم', border: OutlineInputBorder()),
          items: [
            for (final k in classes)
              DropdownMenuItem(
                  value: k['id'] as int, child: Text('${k['name']} (${k['n']})')),
          ],
          onChanged: (v) {
            cls = classes.firstWhere((k) => k['id'] == v);
            level = '${cls!['level']}';
            _loadLessons();
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: subject,
          decoration: const InputDecoration(labelText: 'المادة', border: OutlineInputBorder()),
          items: [for (final s in subjects) DropdownMenuItem(value: s, child: Text(s))],
          onChanged: (v) {
            subject = v!;
            _loadLessons();
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: level,
          decoration: const InputDecoration(labelText: 'المستوى', border: OutlineInputBorder()),
          items: [for (final l in levels) DropdownMenuItem(value: l, child: Text(l))],
          onChanged: (v) {
            level = v!;
            _loadLessons();
          },
        ),
        const SizedBox(height: 12),
        if (lessons.isNotEmpty)
          DropdownButtonFormField<String>(
            value: lessonTitle,
            decoration: const InputDecoration(labelText: 'الدرس', border: OutlineInputBorder()),
            items: [
              for (final l in lessons)
                DropdownMenuItem(value: '${l['title']}', child: Text('${l['title']}')),
            ],
            onChanged: (v) => setState(() => lessonTitle = v),
          )
        else
          TextField(
              controller: custom,
              decoration: const InputDecoration(
                  labelText: 'عنوان الدرس (لا توجد دروس مسجلة لهذا المستوى)',
                  border: OutlineInputBorder())),
        const SizedBox(height: 20),
        SizedBox(
            height: 52,
            child: FilledButton(
                onPressed: busy ? null : _start, child: const Text('بدء الحصة'))),
        const SizedBox(height: 8),
        const Text(
            'فعّل نقطة اتصال (Hotspot) أو اتصل بشبكة Wi-Fi مشتركة مع المتعلمين قبل البدء.',
            style: TextStyle(fontSize: 13)),
      ]),
    );
  }
}

// ===================== إدارة الحصة =====================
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

  String _linkText(Participant p) => {
        'online': 'متصل',
        'background': 'في الخلفية',
        'offline': 'غير متصل'
      }[p.link]!;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: s,
        builder: (context, _) {
          final acc = s.participants.values.where((p) => p.approval == 'accepted').toList();
          final off = acc.where((p) => p.link == 'offline').length;
          final missing = s.missing;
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
                        if (!await confirm(context, 'إنهاء الحصة؟')) return;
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
                    Text('${s.className} • ${s.subject}'),
                    Text('متصلون: ${acc.length - off}   غير متصلين: $off   لم ينضموا: ${missing.length}'),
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
                          subtitle: Text(
                              '${p.approval == 'pending' ? 'بانتظار القبول' : p.approval == 'rejected' ? 'مرفوض' : _linkText(p)}'
                              '${p.inRoster ? '' : ' • غير مدرج في القسم'}'),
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
                      if (missing.isNotEmpty) ...[
                        const Divider(),
                        Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text('لم ينضموا بعد (${missing.length})',
                                style: const TextStyle(fontWeight: FontWeight.bold))),
                        for (final n in missing)
                          ListTile(
                              dense: true,
                              leading: const Icon(Icons.person_outline),
                              title: Text(n)),
                      ],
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
