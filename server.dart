import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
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
}

class Answer {
  Answer(this.id, this.pid, this.name, this.qid, this.text) : at = DateTime.now();
  final String id, pid, name, qid, text;
  final DateTime at;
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
  Timer? _watch;
  String code = '';
  String title = '';
  String question = '';
  int qNo = 0;
  String phase = 'open'; // open | paused | closed
  String? summary;
  List<String> ips = [];
  String className = '';
  String subject = '';
  final Map<String, String> _roster = {};
  final participants = <String, Participant>{};
  final answers = <Answer>[];
  final events = <LogEvent>[];
  final _chPid = <WebSocketChannel, String>{};
  final _seen = <String>{};

  String get qid => 'q$qNo';

  /// أسماء المدرجين في القسم ولم يطلبوا الانضمام بعد.
  List<String> get missing {
    final joined = participants.values
        .where((p) => p.approval != 'rejected')
        .map((p) => normName(p.name))
        .toSet();
    return [
      for (final e in _roster.entries)
        if (!joined.contains(e.key)) e.value
    ];
  }

  Future<void> start(String lessonTitle,
      {String className = '', String subject = '', List<String> roster = const []}) async {
    title = lessonTitle;
    this.className = className;
    this.subject = subject;
    for (final n in roster) {
      _roster[normName(n)] = n;
    }
    code = (100000 + Random.secure().nextInt(900000)).toString();
    final handler = webSocketHandler((WebSocketChannel ch, String? protocol) {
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
    _http = await io.serve(handler, InternetAddress.anyIPv4, 8080);
    ips = await _localIps();
    _watch = Timer.periodic(const Duration(seconds: 3), (_) => _check());
    notifyListeners();
  }

  Future<List<String>> _localIps() async {
    final list = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false);
    return [for (final i in list) for (final a in i.addresses) a.address];
  }

  Future<void> stop() async {
    _watch?.cancel();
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
    if (t == 'join') {
      if (m['code'] != code) {
        _send(ch, {'t': 'error', 'msg': 'رمز الحصة غير صحيح'});
        return;
      }
      final id = '${m['cid']}';
      final name = '${m['name']}'.trim();
      var p = participants[id];
      if (p == null) {
        final display = _roster[normName(name)];
        p = Participant(id, display ?? (name.isEmpty ? 'متعلم' : name));
        p.inRoster = display != null;
        participants[id] = p;
        _log(p.inRoster ? 'طلب انضمام: ${p.name}' : 'طلب انضمام (غير مدرج في القسم): ${p.name}');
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
        final ok = phase == 'open' && m['qid'] == qid;
        if (ok && _seen.add(aid)) {
          answers.add(Answer(aid, p.id, p.name, qid, '${m['text']}'));
          _log('وصلت إجابة من ${p.name}');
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
    p.approval = 'accepted';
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

  void setQuestion(String text) {
    qNo++;
    question = text;
    summary = null;
    phase = 'open';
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

  List<Answer> get currentAnswers => answers.where((a) => a.qid == qid).toList();

  // ---------- مساعدات ----------
  Map<String, dynamic> _stateFor() => {
        't': 'state',
        'title': title,
        'phase': phase,
        'qid': qid,
        'question': question,
        'shown': [
          for (final a in answers)
            if (a.shown && a.qid == qid) a.text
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
