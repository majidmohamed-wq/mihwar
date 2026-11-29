import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    final trackC = TextEditingController();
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
            const SizedBox(height: 8),
            TextField(
                controller: trackC,
                decoration: const InputDecoration(labelText: 'المسلك / الشعبة (اختياري)')),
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
      await Db.i.addClass(nameC.text.trim(), level, trackC.text.trim());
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
                    subtitle: Text(
                        '${k['level']}${('${k['track'] ?? ''}').isEmpty ? '' : ' • ${k['track']}'} • ${k['n']} متعلم\nكود القسم: ${k['code']}'),
                    isThreeLine: true,
                    onTap: () async {
                      await Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  ClassDetail(
                                      id: k['id'] as int,
                                      name: '${k['name']}',
                                      code: '${k['code']}')));
                      _load();
                    },
                  ),
              ]),
      );
}

class ClassDetail extends StatefulWidget {
  const ClassDetail({super.key, required this.id, required this.name, required this.code});
  final int id;
  final String name, code;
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

  Future<void> _addNew(List<String> names) async {
    final existing = students.map((s) => normName('${s['name']}')).toSet();
    final fresh = names.where((n) => !existing.contains(normName(n))).toList();
    if (fresh.isEmpty) {
      _snack('لم يُعثر على أسماء جديدة');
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
  }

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
      await _addNew(parseRosterBytes(f.bytes!, f.name));
    } catch (e) {
      _snack('تعذر استيراد الملف. استعمل xlsx أو csv، واجعل الأسماء في عمود واحد.');
    }
  }

  Future<void> _paste() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('لصق الأسماء'),
        content: TextField(
            controller: c,
            minLines: 6,
            maxLines: 10,
            decoration: const InputDecoration(hintText: 'اسم متعلم في كل سطر')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('متابعة')),
        ],
      ),
    );
    if (ok != true) return;
    await _addNew(parseRosterBytes(Uint8List.fromList(utf8.encode(c.text)), 'paste.txt'));
  }

  Future<void> _rename(DbRow s) async {
    final n = await askText(context, 'تعديل الاسم', 'الاسم الكامل', initial: '${s['name']}');
    if (n == null) return;
    await Db.i.renameStudent(s['id'] as int, n);
    _load();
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
          IconButton(icon: const Icon(Icons.content_paste), tooltip: 'لصق أسماء', onPressed: _paste),
          IconButton(icon: const Icon(Icons.person_add), tooltip: 'إضافة متعلم', onPressed: _addOne),
          IconButton(icon: const Icon(Icons.delete), tooltip: 'حذف القسم', onPressed: _deleteClass),
        ]),
        body: Column(children: [
          Card(
            margin: const EdgeInsets.all(12),
            child: ListTile(
              leading: const Icon(Icons.vpn_key),
              title: Text(widget.code,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, letterSpacing: 2)),
              subtitle: const Text('كود القسم الثابت — يعطيه الأستاذ للمتعلمين'),
              trailing: IconButton(
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: widget.code));
                    _snack('تم نسخ الكود');
                  }),
            ),
          ),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('عدد المتعلمين: ${students.length}'))),
          Expanded(
            child: students.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                        child: Text(
                            'لا يوجد متعلمون. استورد لائحة من Excel أو الصق الأسماء أو أضفهم يدوياً.',
                            textAlign: TextAlign.center)))
                : ListView(children: [
                    for (final s in students)
                      ListTile(
                        leading: const Icon(Icons.person),
                        title: Text('${s['name']}'),
                        onTap: () => _rename(s),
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
          className: '${cls!['name']}',
          subject: subject,
          classCode: '${cls!['code']}',
          roster: names);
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
  final note = TextEditingController();
  final sum = TextEditingController();
  final supTitle = TextEditingController();
  final supText = TextEditingController();
  String stage = stages[0];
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

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  String _linkText(Participant p) => {
        'online': 'متصل الآن',
        'background': 'في الخلفية',
        'offline': 'غير متصل'
      }[p.link]!;

  Color _linkColor(Participant? p) {
    if (p == null) return Colors.grey.shade400;
    switch (p.link) {
      case 'online':
        return Colors.green;
      case 'background':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  Future<void> _pickImage() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      if (res == null) return;
      final f = res.files.single;
      if (f.bytes == null) {
        _snack('تعذر قراءة الصورة');
        return;
      }
      if (f.bytes!.length > 12 * 1024 * 1024) {
        _snack('الصورة كبيرة جداً (أكثر من 12 ميغابايت)');
        return;
      }
      final t = supTitle.text.trim();
      s.setSupportImage(f.bytes!, f.extension ?? 'jpg', t.isEmpty ? f.name : t);
    } catch (e) {
      _snack('تعذر اختيار الصورة');
    }
  }

  Widget _participantsTab() {
    final pending = s.participants.values.where((p) => p.approval == 'pending').toList();
    return ListView(children: [
      for (final p in pending)
        ListTile(
          tileColor: Colors.amber.shade50,
          leading: const Icon(Icons.how_to_reg),
          title: Text(p.name),
          subtitle: Text(p.conflictWith != null
              ? 'تنبيه: هذا الاسم متصل بجهاز آخر الآن. القبول يستبدل الجهاز السابق.'
              : 'طلب انضمام'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
                icon: const Icon(Icons.check_circle, color: Colors.green),
                onPressed: () => s.accept(p.id)),
            IconButton(
                icon: const Icon(Icons.cancel, color: Colors.red),
                onPressed: () => s.reject(p.id)),
          ]),
        ),
      if (s.hasRoster)
        for (final n in s.rosterNames)
          Builder(builder: (context) {
            final p = s.acceptedByName(n);
            return ListTile(
              dense: true,
              leading: CircleAvatar(radius: 7, backgroundColor: _linkColor(p)),
              title: Text(n),
              trailing: Text(p == null ? 'لم ينضم' : _linkText(p)),
            );
          })
      else
        for (final p in s.participants.values.where((p) => p.approval == 'accepted'))
          ListTile(
            dense: true,
            leading: CircleAvatar(radius: 7, backgroundColor: _linkColor(p)),
            title: Text(p.name),
            trailing: Text(_linkText(p)),
          ),
    ]);
  }

  Widget _supportTab() {
    final sup = s.support;
    return ListView(padding: const EdgeInsets.all(12), children: [
      TextField(
          controller: supTitle,
          decoration: const InputDecoration(
              labelText: 'عنوان الدعامة (اختياري)', border: OutlineInputBorder())),
      const SizedBox(height: 8),
      FilledButton.icon(
          icon: const Icon(Icons.image),
          label: const Text('اختيار صورة / خريطة / وثيقة مصورة'),
          onPressed: _pickImage),
      const Divider(height: 28),
      TextField(
          controller: supText,
          minLines: 4,
          maxLines: 10,
          decoration: const InputDecoration(
              labelText: 'نص تاريخي أو وثيقة مكتوبة', border: OutlineInputBorder())),
      const SizedBox(height: 8),
      OutlinedButton(
          onPressed: () {
            if (supText.text.trim().isEmpty) return;
            s.setSupportText(supTitle.text.trim(), supText.text.trim());
          },
          child: const Text('عرض النص كدعامة')),
      if (sup != null) ...[
        const Divider(height: 28),
        Text('الدعامة المعروضة الآن: ${sup['title'] ?? ''}',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (sup['kind'] == 'image' && s.supportBytes != null)
          SizedBox(height: 220, child: Image.memory(s.supportBytes!, fit: BoxFit.contain)),
        if (sup['kind'] == 'text') Text('${sup['text']}'),
        TextButton(onPressed: s.clearSupport, child: const Text('إزالة الدعامة')),
      ],
    ]);
  }

  Widget _questionTab() => ListView(padding: const EdgeInsets.all(12), children: [
        const Text('مرحلة الاشتغال'),
        Wrap(spacing: 6, children: [
          for (final g in stages)
            ChoiceChip(
                label: Text(g), selected: stage == g, onSelected: (_) => setState(() => stage = g)),
        ]),
        const SizedBox(height: 8),
        TextField(
            controller: q,
            minLines: 2,
            maxLines: 5,
            decoration:
                const InputDecoration(labelText: 'نص السؤال', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        FilledButton(
            onPressed: () {
              if (q.text.trim().isNotEmpty) s.setQuestion(q.text.trim(), stage);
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
        TextField(
            controller: note,
            decoration: const InputDecoration(
                labelText: 'توضيح أو توجيه للجميع', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => s.setNote(note.text), child: const Text('نشر التوضيح')),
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
      ]);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: s,
        builder: (context, _) => DefaultTabController(
          length: 5,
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
                Tab(text: 'الدعامة'),
                Tab(text: 'السؤال والإجابات'),
                Tab(text: 'الخلاصة'),
                Tab(text: 'الإشعارات'),
              ]),
            ),
            body: Column(children: [
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.primaryContainer,
                padding: const EdgeInsets.all(10),
                child: Column(children: [
                  Text('كود القسم: ${s.code}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  Text('${s.className} • ${s.subject}'),
                  Text('عدد المتصلين: ${s.connected} / ${s.total}',
                      style: const TextStyle(fontSize: 16)),
                  Text('عنوان الخادم (احتياطي): ${s.ips.isEmpty ? "غير متاح" : s.ips.join(" ، ")}',
                      style: const TextStyle(fontSize: 12), textDirection: TextDirection.ltr),
                ]),
              ),
              Expanded(
                child: TabBarView(children: [
                  _participantsTab(),
                  _supportTab(),
                  _questionTab(),
                  ListView(padding: const EdgeInsets.all(12), children: [
                    TextField(
                        controller: sum,
                        minLines: 6,
                        maxLines: 12,
                        decoration: const InputDecoration(
                            labelText: 'المنتوج النهائي - خلاصة الدرس',
                            border: OutlineInputBorder())),
                    const SizedBox(height: 8),
                    FilledButton(
                        onPressed: () => s.publishSummary(sum.text),
                        child: const Text('اعتماد الخلاصة وإرسالها للمتعلمين')),
                    if (s.summary != null)
                      TextButton(
                          onPressed: () => s.publishSummary(''),
                          child: const Text('إخفاء الخلاصة')),
                  ]),
                  ListView(children: [
                    for (final e in s.events)
                      ListTile(dense: true, title: Text(e.text), trailing: Text(hm(e.at))),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      );
}
