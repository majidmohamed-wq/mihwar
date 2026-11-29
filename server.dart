import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'roster.dart';

class Participant {
  Participant(this.id, this.name);
  final String id;
  String name;
  String approval = 'pending'; // pending | accepted | rejected
  String link = 'online'; // online | background | offline
  DateTime lastBeat = DateTime.now();
  WebSocketChannel? ch;
  bool inRoster = false;
  String? conflictWith; // معرّف جهاز آخر متصل بالاسم نفسه
}

class Answer {
  Answer(this.id, this.pid, this.name, this.qid, this.text) : at = DateTime.now();
  final String id, pid, name, qid;
  String text;
  DateTime at;
  bool shown = false;
}

class LogEvent {
  LogEvent(this.text) : at = DateTime.now();
  final DateTime at;
  final String text;
}

/// خادم الحصة: يعمل داخل هاتف الأستاذ.
class ClassroomServer extends ChangeNotifier {
  HttpServer? _http;
  RawDatagramSocket? _udp;
  Timer? _watch, _beacon;
  String code = '';
  String title = '';
  String className = '';
  String subject = '';
  String question = '';
  String stage = '';
  String note = '';
  int qNo = 0;
  String phase = 'open'; // open | paused | closed
  String? summary;
  Map<String, dynamic>? support;
  Uint8List? _supBytes;
  String _supMime = 'image/jpeg';
  int _supVer = 0;
  List<String> ips = [];
  final Map<String, String> _roster = {}; // اسم موحّد -> الاسم الأصلي
  final participants = <String, Participant>{};
  final answers = <Answer>[];
  final events = <LogEvent>[];
  final _chPid = <WebSocketChannel, String>{};
  final _seen = <String>{};

  String get qid => 'q$qNo';
  bool get hasRoster => _roster.isNotEmpty;
  List<String> get rosterNames => _roster.values.toList();
  Uint8List? get supportBytes => _supBytes;
  List<Answer> get currentAnswers => answers.where((a) => a.qid == qid).toList();

  int get connected =>
      participants.values.where((p) => p.approval == 'accepted' && p.link != 'offline').length;
  int get total => _roster.isEmpty
      ? participants.values.where((p) => p.approval == 'accepted').length
      : _roster.length;

  Participant? acceptedByName(String display) {
    final k = normName(display);
    for (final p in participants.values) {
      if (p.approval == 'accepted' && normName(p.name) == k) return p;
    }
    return null;
  }

  bool _taken(String key) => participants.values.any(
      (p) => p.approval == 'accepted' && normName(p.name) == key && p.link != 'offline');

  Future<void> start(String lessonTitle,
      {String className = '',
      String subject = '',
      String classCode = '',
      List<String> roster = const []}) async {
    title = lessonTitle;
    this.className = className;
    this.subject = subject;
    code = classCode.isEmpty
        ? 'MIH-${1000 + Random.secure().nextInt(9000)}'
        : normCode(classCode);
    for (final n in roster) {
      _roster[normName(n)] = n;
    }
    final ws = webSocketHandler((WebSocketChannel ch, String? protocol) {
      ch.stream.listen(
        (raw) {
          try {
            _handle(ch, jsonDecode(raw as String) as Map<String, dynamic>);
          } catch (_) {}
        },
        onDone: () => _chPid.remove(ch),
        onError: (_) => _chPid.remove(ch),
      );
    });
    FutureOr<Response> handler(Request req) {
      final seg = req.url.pathSegments;
      if (seg.length == 2 &&
          seg[0] == 'support' &&
          _supBytes != null &&
          seg[1] == '$_supVer') {
        return Response.ok(_supBytes!,
            headers: {'content-type': _supMime, 'cache-control': 'max-age=3600'});
      }
      return ws(req);
    }

    _http = await io.serve(handler, InternetAddress.anyIPv4, 8080);
    ips = await _localIps();
    await _startBeacon();
    _watch = Timer.periodic(const Duration(seconds: 3), (_) => _check());
    notifyListeners();
  }

  Future<List<String>> _localIps() async {
    final list = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false);
    return [for (final i in list) for (final a in i.addresses) a.address];
  }

  /// بثّ دوري على الشبكة المحلية ليجد هاتفُ المتعلم هاتفَ الأستاذ تلقائياً.
  Future<void> _startBeacon() async {
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      s.broadcastEnabled = true;
      _udp = s;
      final targets = <String>{'255.255.255.255'};
      for (final ip in ips) {
        final p = ip.split('.');
        if (p.length == 4) targets.add('${p[0]}.${p[1]}.${p[2]}.255');
      }
      final data = utf8.encode('MIHWAR|$code|8080');
      _beacon = Timer.periodic(const Duration(seconds: 2), (_) {
        for (final t in targets) {
          try {
            _udp?.send(data, InternetAddress(t), 8081);
          } catch (_) {}
        }
      });
    } catch (_) {}
  }

  Future<void> stop() async {
    _watch?.cancel();
    _beacon?.cancel();
    _udp?.close();
    for (final p in participants.values) {
      try {
        await p.ch?.sink.close();
      } catch (_) {}
    }
    await _http?.close(force: true);
  }

  // ---------- رسائل المتعلمين ----------
  void _handle(WebSocketChannel ch, Map<String, dynamic> m) {
    final t = m['t'];
    if (t == 'hello') {
      if (normCode('${m['code']}') != code) {
        _send(ch, {'t': 'error', 'msg': 'كود القسم غير صحيح'});
        return;
      }
      _send(ch, {
        't': 'roster',
        'className': className,
        'title': title,
        'free': _roster.isEmpty,
        'names': [
          for (final e in _roster.entries) {'n': e.value, 'taken': _taken(e.key)}
        ],
      });
      return;
    }
    if (t == 'join') {
      if (normCode('${m['code']}') != code) {
        _send(ch, {'t': 'error', 'msg': 'كود القسم غير صحيح'});
        return;
      }
      final id = '${m['cid']}';
      final name = '${m['name']}'.trim();
      final key = normName(name);
      final display = _roster[key];
      if (_roster.isNotEmpty && display == null) {
        _send(ch, {'t': 'error', 'msg': 'الاسم غير موجود في لائحة القسم'});
        return;
      }
      var p = participants[id];
      if (p == null) {
        p = Participant(id, display ?? (name.isEmpty ? 'متعلم' : name));
        p.inRoster = display != null;
        for (final o in participants.values) {
          if (o.id != id &&
              o.approval == 'accepted' &&
              normName(o.name) == key &&
              o.link != 'offline') {
            p.conflictWith = o.id;
          }
        }
        participants[id] = p;
        _log(p.conflictWith != null
            ? 'طلب انضمام بالاسم نفسه من جهاز ثانٍ: ${p.name}'
            : 'طلب انضمام: ${p.name}');
      }
      p.ch = ch;
      _chPid[ch] = id;
      p.lastBeat = DateTime.now();
      if (p.approval == 'accepted') _setLink(p, 'online');
      if (p.approval == 'rejected') {
        _send(ch, {'t': 'rejected'});
      } else if (p.approval == 'accepted') {
        _send(ch, _stateFor());
      } else {
        _send(ch, {'t': 'pending'});
      }
      notifyListeners();
      return;
    }
    final pid = _chPid[ch];
    final p = pid == null ? null : participants[pid];
    if (p == null || p.approval != 'accepted') return;
    switch (t) {
      case 'hb':
        p.lastBeat = DateTime.now();
        if (p.link == 'offline') _setLink(p, 'online');
        break;
      case 'bg':
        p.lastBeat = DateTime.now();
        _setLink(p, 'background');
        break;
      case 'fg':
        p.lastBeat = DateTime.now();
        _setLink(p, 'online');
        break;
      case 'answer':
        final aid = '${m['aid']}';
        var ok = phase == 'open' && m['qid'] == qid;
        if (ok && _seen.add(aid)) {
          final idx = answers.indexWhere((a) => a.pid == p.id && a.qid == qid);
          if (idx >= 0) {
            if (answers[idx].shown) {
              ok = false;
            } else {
              answers[idx].text = '${m['text']}';
              answers[idx].at = DateTime.now();
              _log('عدّل ${p.name} إجابته');
            }
          } else {
            answers.add(Answer(aid, p.id, p.name, qid, '${m['text']}'));
            _log('وصلت إجابة من ${p.name}');
          }
        }
        _send(ch, {'t': 'ack', 'aid': aid, 'ok': ok});
        break;
    }
    notifyListeners();
  }

  void _setLink(Participant p, String to) {
    if (p.link == to) return;
    final from = p.link;
    p.link = to;
    if (to == 'offline') {
      _log('غادر ${p.name} الحصة (انقطع الاتصال)');
    } else if (to == 'background') {
      _log('انتقل ${p.name} مؤقتاً إلى تطبيق آخر');
    } else if (from == 'offline') {
      _log('عاد ${p.name} إلى الحصة');
    } else {
      _log('عاد ${p.name} إلى التطبيق');
    }
    notifyListeners();
  }

  void _check() {
    final now = DateTime.now();
    for (final p in participants.values) {
      if (p.approval != 'accepted' || p.link == 'offline') continue;
      final limit = p.link == 'background' ? 40 : 12;
      if (now.difference(p.lastBeat).inSeconds > limit) _setLink(p, 'offline');
    }
  }

  // ---------- أوامر الأستاذ ----------
  void accept(String id) {
    final p = participants[id];
    if (p == null) return;
    final key = normName(p.name);
    for (final o in participants.values) {
      if (o.id != id && o.approval == 'accepted' && normName(o.name) == key) {
        o.approval = 'rejected';
        _send(o.ch, {'t': 'rejected'});
        _log('تم استبدال الجهاز السابق للمتعلم ${o.name}');
      }
    }
    p.approval = 'accepted';
    p.conflictWith = null;
    p.link = 'online';
    p.lastBeat = DateTime.now();
    _log('تم قبول ${p.name}');
    _send(p.ch, _stateFor());
    notifyListeners();
  }

  void reject(String id) {
    final p = participants[id];
    if (p == null) return;
    p.approval = 'rejected';
    _send(p.ch, {'t': 'rejected'});
    notifyListeners();
  }

  void setQuestion(String text, String stg) {
    qNo++;
    question = text;
    stage = stg;
    note = '';
    summary = null;
    phase = 'open';
    _broadcast();
  }

  void setNote(String text) {
    note = text.trim();
    _broadcast();
  }

  void setPhase(String ph) {
    phase = ph;
    _broadcast();
  }

  void toggleShow(String answerId) {
    final a = answers.firstWhere((x) => x.id == answerId);
    a.shown = !a.shown;
    _broadcast();
  }

  void publishSummary(String text) {
    summary = text.trim().isEmpty ? null : text.trim();
    _broadcast();
  }

  void setSupportImage(Uint8List bytes, String ext, String supTitle) {
    _supBytes = bytes;
    _supMime = {'png': 'image/png', 'gif': 'image/gif', 'webp': 'image/webp'}[ext.toLowerCase()] ??
        'image/jpeg';
    _supVer++;
    support = {'kind': 'image', 'title': supTitle, 'url': '/support/$_supVer'};
    _broadcast();
  }

  void setSupportText(String supTitle, String text) {
    _supBytes = null;
    support = {'kind': 'text', 'title': supTitle, 'text': text};
    _broadcast();
  }

  void clearSupport() {
    _supBytes = null;
    support = null;
    _broadcast();
  }

  // ---------- مساعدات ----------
  Map<String, dynamic> _stateFor() => {
        't': 'state',
        'title': title,
        'phase': phase,
        'qid': qid,
        'question': question,
        'stage': stage,
        'note': note,
        'support': support,
        'shown': [
          for (final a in answers)
            if (a.shown && a.qid == qid) {'n': a.name, 't': a.text}
        ],
        'summary': summary,
      };

  void _broadcast() {
    final s = _stateFor();
    for (final p in participants.values) {
      if (p.approval == 'accepted') _send(p.ch, s);
    }
    notifyListeners();
  }

  void _send(WebSocketChannel? ch, Map<String, dynamic> m) {
    try {
      ch?.sink.add(jsonEncode(m));
    } catch (_) {}
  }

  void _log(String s) => events.insert(0, LogEvent(s));
}
