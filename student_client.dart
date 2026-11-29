import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// عميل المتعلم: يتصل بخادم هاتف الأستاذ ويعيد الاتصال تلقائياً.
class StudentClient extends ChangeNotifier {
  StudentClient(
      {required this.ip, required this.code, required this.name, required this.cid});
  final String ip, code, name, cid;
  WebSocketChannel? _ch;
  Timer? _hb;
  bool _stopped = false;
  bool connected = false;
  String approval = 'connecting'; // connecting | pending | accepted | rejected
  String? error;
  Map<String, dynamic> state = {};
  final outbox = <Map<String, String>>[];
  final answeredQ = <String>{};

  static Future<String> loadCid() async {
    final sp = await SharedPreferences.getInstance();
    var id = sp.getString('cid');
    if (id == null) {
      id = 'c${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(99999)}';
      await sp.setString('cid', id);
    }
    return id;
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
        break;
      case 'error':
        error = '${m['msg']}';
        stop();
        break;
    }
    notifyListeners();
  }

  void submitAnswer(String text) {
    final qid = '${state['qid']}';
    if (text.trim().isEmpty || answeredQ.contains(qid)) return;
    answeredQ.add(qid);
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
