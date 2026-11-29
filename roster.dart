import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart';

/// توحيد الاسم للمقارنة (إزالة التشكيل وتوحيد الألف والياء والتاء المربوطة).
String normName(String s) {
  var t = s.trim().toLowerCase();
  t = t.replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '');
  t = t.replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه');
  return t.replaceAll(RegExp(r'\s+'), ' ');
}

const _headerWords = [
  'الاسم', 'اسم', 'name', 'الاسم الكامل', 'الاسم والنسب', 'النسب والاسم',
  'النسب', 'رقم', 'الرقم', 'ر.ت', 'ر ت', 'الاسم العائلي', 'الاسم الشخصي',
];

bool _isNumeric(String s) => RegExp(r'^[\d\s.,٠-٩]+$').hasMatch(s);
bool _hasArabic(String s) => RegExp('[\u0600-\u06FF]').hasMatch(s);
bool _hasDigit(String s) => RegExp(r'[\d٠-٩]').hasMatch(s);

List<String> _pickNames(Iterable<List<String>> rows) {
  final headers = _headerWords.map(normName).toSet();
  final out = <String>[];
  final seen = <String>{};
  for (final row in rows) {
    String? name;
    for (final c in row) {
      final v = c.trim();
      if (v.isEmpty) continue;
      if (_hasArabic(v)) {
        name = v;
        break;
      }
    }
    if (name == null) {
      for (final c in row) {
        final v = c.trim();
        if (v.isNotEmpty && !_isNumeric(v) && !_hasDigit(v)) {
          name = v;
          break;
        }
      }
    }
    if (name == null) continue;
    final n = normName(name);
    if (headers.contains(n) || n.startsWith('الاسم ')) continue;
    if (seen.add(n)) out.add(name.replaceAll(RegExp(r'\s+'), ' ').trim());
  }
  return out;
}

/// يقرأ أسماء المتعلمين من ملف Excel (xlsx) أو CSV/TXT: عمود الاسم الكامل.
List<String> parseRosterBytes(Uint8List bytes, String fileName) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.csv') || lower.endsWith('.txt')) {
    final text = utf8.decode(bytes, allowMalformed: true).replaceAll('\uFEFF', '');
    final rows = text
        .split(RegExp(r'\r?\n'))
        .map((l) => l.split(RegExp(r'[,;\t]')).toList());
    return _pickNames(rows);
  }
  final ex = Excel.decodeBytes(bytes);
  final rows = <List<String>>[];
  for (final t in ex.tables.values) {
    for (final r in t.rows) {
      rows.add([for (final c in r) c?.value?.toString() ?? '']);
    }
    break; // الورقة الأولى فقط
  }
  return _pickNames(rows);
}

/// توحيد كود القسم: MIH-XXXX
String normCode(String s) {
  var t = s.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  if (!t.startsWith('MIH-') && t.length == 4) t = 'MIH-$t';
  return t;
}
