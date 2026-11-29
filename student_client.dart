import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'roster.dart';

/// عميل المتعلم: يجد هاتف الأستاذ، يتصل به، ويعيد الاتصال تلقائياً.
class StudentClient extends ChangeNotifier {
  StudentClient(
      {required this.ip, required String code, required this.name, required this.cid})
      : code = normCode(code);
  final String ip, code, name, cid;
  String get base => 'http://$ip:8080';
  WebSocketChannel? _ch;
  Timer? _hb;
  bool _stopped = false;
  bool connected = false;
  String approval = 'connecting'; // connecting | pending | accepted | rejected
  String? error;
  String? notice;
  Map<String, dynamic> state = {};
  final outbox = <Map<String, String>>[];
  final myAnswers = <String, String>{};

  static Future<String> loadCid() async {
    final sp = await SharedPreferences.getInstance();
    var id = sp.getString('cid');
    if (id == null) {
      id = 'c${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(99999)}';
      await sp.setString('cid', id);
    }
    return id;
  }

  /// يبحث عن هاتف الأستاذ على الشبكة المحلية بواسطة كود القسم.
  static Future<String?> discover(String code,
      {Duration timeout = const Duration(seconds: 6)}) async {
    final want = normCode(code);
    RawDatagramSocket sock;
    try {
      sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 8081, reuseAddress: true);
    } catch (_) {
      return null;
    }
    final c = Completer<String?>();
    final sub = sock.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = sock.receive();
      if (d == null) return;
      final parts = utf8.decode(d.data, allowMalformed: true).split('|');
      if (parts.length >= 2 && parts[0] == 'MIHWAR' && parts[1] == want && !c.isCompleted) {
        c.complete(d.address.address);
      }
    });
    final r = await c.future.timeout(timeout, onTimeout: () => null);
    await sub.cancel();
    sock.close();
    return r;
  }

  /// يطلب من الخادم لائحة أسماء القسم.
  static Future<Map<String, dynamic>> fetchRoster(String ip, String code) async {
    final ch = WebSocketChannel.connect(Uri.parse('ws://$ip:8080/ws'));
    try {
      await ch.ready.timeout(const Duration(seconds: 6));
      ch.sink.add(jsonEncode({'t': 'hello', 'code': normCode(code)}));
      final raw = await ch.stream.first.timeout(const Duration(seconds: 6));
      return jsonDecode(raw as String) as Map<String, dynamic>;
    } finally {
      try {
        ch.sink.close();
      } catch (_) {}
    }
  }

  Future<void> connect() async {
    while (!_stopped) {
      try {
        final ch = WebSocketChannel.connect(Uri.parse('ws://$ip:8080/ws'));
        await ch.ready.timeout(const Duration(seconds: 6));
        _ch = ch;
        connected = true;
        notifyListeners();
        _send({'t': 'join', 'code': code, 'name': name, 'cid': cid});
        _flush();
        _hb?.cancel();
        _hb = Timer.periodic(const Duration(seconds: 4), (_) => _send({'t': 'hb'}));
        final done = Completer<void>();
        ch.stream.listen(_onMsg,
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
            onError: (_) {
              if (!done.isCompleted) done.complete();
            },
            cancelOnError: true);
        await done.future;
      } catch (_) {}
      connected = false;
      _hb?.cancel();
      _ch = null;
      notifyListeners();
      if (_stopped) break;
      await Future.delayed(const Duration(seconds: 2));
    }
  }

  void _onMsg(dynamic raw) {
    final m = jsonDecode(raw as String) as Map<String, dynamic>;
    switch (m['t']) {
      case 'pending':
        approval = 'pending';
        break;
      case 'rejected':
        approval = 'rejected';
        break;
      case 'state':
        approval = 'accepted';
        state = m;
        break;
      case 'ack':
        outbox.removeWhere((e) => e['aid'] == m['aid']);
        notice = m['ok'] == false
            ? 'لم تُسجَّل الإجابة: الباب مغلق أو عرض الأستاذ إجابتك'
            : null;
        break;
      case 'error':
        error = '${m['msg']}';
        stop();
        break;
    }
    notifyListeners();
  }

  /// يرسل الإجابة (أو يعدّلها إن أُرسلت سابقاً ولم يعرضها الأستاذ).
  void submitAnswer(String text) {
    final qid = '${state['qid']}';
    if (text.trim().isEmpty) return;
    myAnswers[qid] = text.trim();
    outbox.add({
      'aid': '$cid-${DateTime.now().microsecondsSinceEpoch}',
      'qid': qid,
      'text': text.trim()
    });
    _flush();
    notifyListeners();
  }

  void _flush() {
    for (final e in outbox) {
      _send({'t': 'answer', ...e});
    }
  }

  void setForeground(bool fg) => _send({'t': fg ? 'fg' : 'bg'});

  void _send(Map<String, dynamic> m) {
    try {
      _ch?.sink.add(jsonEncode(m));
    } catch (_) {}
  }

  void stop() {
    _stopped = true;
    _hb?.cancel();
    try {
      _ch?.sink.close();
    } catch (_) {}
  }
}
