import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'providers.dart';

/// Models are referenced as "providerId|modelId".
class App extends ChangeNotifier {
  final vault = const FlutterSecureStorage();
  late SharedPreferences prefs;
  List sessions = [];
  final clients = <http.Client>{};
  bool busy = false, stopped = false;

  Future<void> load() async {
    prefs = await SharedPreferences.getInstance();
    for (final c in list('custom')) {
      final j = jsonDecode(c);
      providers.add(Provider(j['id'], j['name'], j['base']));
    }
    db = await openDatabase('fundi.db', version: 1, onCreate: (d, v) => d.execute('CREATE TABLE sessions(id INTEGER PRIMARY KEY, data TEXT)'));
    final rows = await db.query('sessions', orderBy: 'id');
    sessions = [for (final row in rows) jsonDecode(row['data'] as String)];
    final old = prefs.getString('sessions');
    if (rows.isEmpty && old != null) {
      sessions = jsonDecode(old);
      save();
      await prefs.remove('sessions');
    }
  }

  late Database db;

  Future<void> addCustom(String name, String base) async {
    final p = Provider('c_${DateTime.now().millisecondsSinceEpoch}', name, base);
    providers.add(p);
    await setList('custom', [...list('custom'), jsonEncode({'id': p.id, 'name': name, 'base': base})]);
  }

  List<String> list(String k) => prefs.getStringList(k) ?? [];
  Future<void> setList(String k, List<String> v) async {
    await prefs.setStringList(k, v);
    notifyListeners();
  }

  void save() {
    final data = sessions.map(jsonEncode).toList();
    db.transaction((t) async {
      await t.delete('sessions');
      for (var i = 0; i < data.length; i++) {
        await t.insert('sessions', {'id': i, 'data': data[i]});
      }
    });
    notifyListeners();
  }

  Future<int> connect(Provider p, String key) async {
    await vault.write(key: p.id, value: key);
    final found = await p.models(key);
    await setList('models', [
      ...list('models').where((m) => !m.startsWith('${p.id}|')),
      for (final m in found.keys) '${p.id}|$m'
    ]);
    final info = jsonDecode(prefs.getString('info') ?? '{}');
    found.forEach((m, d) => info['${p.id}|$m'] = d);
    await prefs.setString('info', jsonEncode(info));
    return found.length;
  }

  Future<void> disconnect(Provider p) async {
    await vault.delete(key: p.id);
    await setList('models', list('models').where((m) => !m.startsWith('${p.id}|')).toList());
  }

  Future<String?> _ask(Map s, String ref, String stage, List<Map<String, String>> msgs) async {
    if (stopped) return null;
    final e = {'who': ref, 'stage': stage, 'text': '', 'ok': true};
    (s['entries'] as List).add(e);
    notifyListeners();
    final c = http.Client();
    clients.add(c);
    final usage = {};
    try {
      final i = ref.indexOf('|');
      final p = providers.firstWhere((p) => p.id == ref.substring(0, i));
      final key = await vault.read(key: p.id);
      if (key == null) throw '${p.name} is not connected';
      await prefs.setInt('requests', (prefs.getInt('requests') ?? 0) + 1);
      await for (final t in p.chat(key, ref.substring(i + 1), msgs, c, usage, temp: prefs.getDouble('temp'), max: prefs.getInt('max'))) {
        e['text'] = '${e['text']}$t';
        notifyListeners();
      }
      if (e['text'] == '') throw 'Empty response';
      return e['text'] as String;
    } catch (err) {
      e['ok'] = false;
      e['text'] = '${e['text']}\n\n⚠ ${stopped ? 'Stopped' : err}';
      return null;
    } finally {
      if (usage.isNotEmpty) {
        e['tokens'] = '${usage['in'] ?? '?'} in · ${usage['out'] ?? '?'} out tokens';
        prefs.setInt('tokIn', (prefs.getInt('tokIn') ?? 0) + ((usage['in'] ?? 0) as int));
        prefs.setInt('tokOut', (prefs.getInt('tokOut') ?? 0) + ((usage['out'] ?? 0) as int));
      }
      clients.remove(c);
      c.close();
    }
  }

  /// Earlier questions and successful answers (the Judge's, in a Council).
  List<Map<String, String>> _history(Map s) => [
        for (final e in s['entries'])
          if (e['who'] == 'you')
            {'role': 'user', 'content': e['text']}
          else if (e['ok'] == true && (s['judge'] == null || e['stage'] == 'Judgement'))
            {'role': 'assistant', 'content': e['text']}
      ];

  Future<void> send(Map s, String q) async {
    if (busy) return;
    busy = true;
    stopped = false;
    if (!sessions.contains(s)) sessions.insert(0, s..['title'] = q);
    final past = _history(s);
    (s['entries'] as List).add({'who': 'you', 'stage': '', 'text': q, 'ok': true});
    final models = List<String>.from(s['models']);
    List<Map<String, String>> user(String t) => [...past, {'role': 'user', 'content': t}];

    if (s['judge'] == null) {
      await _ask(s, models.first, '', user(q));
    } else {
      final log = StringBuffer();
      Future<void> stage(String name, String Function() prompt) async {
        final text = prompt();
        final out = await Future.wait(models.map((m) => _ask(s, m, name, user(text))));
        for (var i = 0; i < models.length; i++) {
          if (out[i] != null) log.writeln('### $name, ${models[i]}\n${out[i]}\n');
        }
      }

      await stage('Independent analysis', () => q);
      if (log.isNotEmpty && s['full'] == true) {
        await stage('Cross-review', () => 'Question: $q\n\nAnswers so far:\n$log\nReview the other answers. Note strong and weak arguments, gaps, contradictions, errors and alternatives.');
        for (var r = 1; r <= (s['rounds'] as int); r++) {
          await stage('Debate round $r', () => 'Question: $q\n\nDiscussion so far:\n$log\nChallenge conclusions you disagree with, defend or revise your own, and concede valid points.');
        }
      }
      if (log.isNotEmpty) {
        await _ask(s, s['judge'], 'Judgement', user('You are the Judge. Question: $q\n\nDiscussion:\n$log\nGive the final answer. Weigh arguments on merit, not majority. Identify faulty reasoning, explain important disagreements, keep unresolved ones open and state your uncertainty.'));
      }
    }
    busy = false;
    save();
  }

  void stop() {
    stopped = true;
    for (final c in clients.toList()) {
      c.close();
    }
  }
}
