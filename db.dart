import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

const levels = ['الجذع المشترك', 'الأولى باكالوريا', 'الثانية باكالوريا'];
const subjects = ['التاريخ', 'الجغرافيا'];

typedef DbRow = Map<String, Object?>;

/// قاعدة البيانات المحلية (SQLite) على هاتف الأستاذ.
class Db {
  Db._();
  static final Db i = Db._();
  late Database _db;

  Future<void> init() async {
    final path = p.join(await getDatabasesPath(), 'mihwar.db');
    _db = await openDatabase(path, version: 2, onCreate: (db, v) async {
      await db.execute(
          'CREATE TABLE teacher(id INTEGER PRIMARY KEY, email TEXT UNIQUE, name TEXT, salt TEXT, hash TEXT)');
      await db.execute(
          'CREATE TABLE klass(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, level TEXT, code TEXT, track TEXT)');
      await db.execute(
          'CREATE TABLE student(id INTEGER PRIMARY KEY AUTOINCREMENT, class_id INTEGER, name TEXT)');
      await db.execute(
          'CREATE TABLE lesson(id INTEGER PRIMARY KEY AUTOINCREMENT, subject TEXT, level TEXT, title TEXT, ord INTEGER)');
    }, onUpgrade: (db, oldV, newV) async {
      if (oldV < 2) {
        await db.execute('ALTER TABLE klass ADD COLUMN code TEXT');
        await db.execute('ALTER TABLE klass ADD COLUMN track TEXT');
        final used = <String>{};
        for (final r in await db.query('klass')) {
          await db.update('klass', {'code': _newCode(used)},
              where: 'id = ?', whereArgs: [r['id']]);
        }
      }
    });
  }

  static String _newCode(Set<String> used) {
    const a = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    while (true) {
      final c = 'MIH-${List.generate(4, (_) => a[r.nextInt(a.length)]).join()}';
      if (used.add(c)) return c;
    }
  }

  // ---------- حساب الأستاذ (محلي، كلمة المرور مشفّرة بملح) ----------
  static String _hash(String pw, String salt) {
    var h = sha256.convert(utf8.encode('$salt:$pw')).bytes;
    final s = utf8.encode(salt);
    for (var i = 0; i < 20000; i++) {
      h = sha256.convert([...h, ...s]).bytes;
    }
    return base64Encode(h);
  }

  Future<bool> hasTeacher() async => (await _db.query('teacher', limit: 1)).isNotEmpty;

  Future<void> register(String email, String name, String pw) async {
    final salt = base64Encode(List<int>.generate(16, (_) => Random.secure().nextInt(256)));
    await _db.insert('teacher', {
      'email': email.trim().toLowerCase(),
      'name': name.trim(),
      'salt': salt,
      'hash': _hash(pw, salt),
    });
  }

  /// يعيد اسم الأستاذ (أو بريده) عند نجاح الدخول، وإلا null.
  Future<String?> login(String email, String pw) async {
    final r = await _db.query('teacher',
        where: 'email = ?', whereArgs: [email.trim().toLowerCase()]);
    if (r.isEmpty) return null;
    final salt = r.first['salt'] as String;
    if (_hash(pw, salt) != r.first['hash']) return null;
    final n = (r.first['name'] as String?) ?? '';
    return n.isEmpty ? '${r.first['email']}' : n;
  }

  // ---------- الأقسام والمتعلمون ----------
  Future<List<DbRow>> classes() => _db.rawQuery(
      'SELECT k.id, k.name, k.level, k.track, k.code, (SELECT COUNT(*) FROM student s WHERE s.class_id = k.id) AS n FROM klass k ORDER BY k.level, k.name');

  Future<int> addClass(String name, String level, String track) async {
    final used = (await _db.query('klass', columns: ['code'])).map((r) => '${r['code']}').toSet();
    return _db.insert('klass',
        {'name': name, 'level': level, 'track': track, 'code': _newCode(used)});
  }

  Future<void> deleteClass(int id) async {
    await _db.delete('student', where: 'class_id = ?', whereArgs: [id]);
    await _db.delete('klass', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<DbRow>> students(int classId) =>
      _db.query('student', where: 'class_id = ?', whereArgs: [classId], orderBy: 'name');

  Future<void> addStudents(int classId, List<String> names) async {
    final b = _db.batch();
    for (final n in names) {
      b.insert('student', {'class_id': classId, 'name': n});
    }
    await b.commit(noResult: true);
  }

  Future<void> renameStudent(int id, String name) async {
    await _db.update('student', {'name': name}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteStudent(int id) async {
    await _db.delete('student', where: 'id = ?', whereArgs: [id]);
  }

  // ---------- الدروس (مادة + مستوى) ----------
  Future<List<DbRow>> lessons(String subject, String level) => _db.query('lesson',
      where: 'subject = ? AND level = ?', whereArgs: [subject, level], orderBy: 'ord, id');

  Future<void> addLesson(String subject, String level, String title) async {
    final c = Sqflite.firstIntValue(await _db.rawQuery(
            'SELECT COUNT(*) FROM lesson WHERE subject = ? AND level = ?', [subject, level])) ??
        0;
    await _db.insert('lesson', {'subject': subject, 'level': level, 'title': title, 'ord': c});
  }

  Future<void> deleteLesson(int id) async {
    await _db.delete('lesson', where: 'id = ?', whereArgs: [id]);
  }
}
