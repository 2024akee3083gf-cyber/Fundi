import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'dart:convert';
import 'providers.dart';
import 'state.dart';

final app = App();
final light = ValueNotifier(false);

Map newSession(List<String> models, {String? judge, bool full = false, int rounds = 1}) => {
      'title': '', 'at': DateTime.now().toString().substring(0, 16),
      'models': models, 'judge': judge, 'full': full, 'rounds': rounds, 'entries': [],
    };

ThemeData look(Brightness b) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF1E90FF), brightness: b, surface: dark ? const Color(0xFF060A16) : null);
  return ThemeData(
    colorScheme: scheme,
    appBarTheme: const AppBarTheme(centerTitle: true, titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 3, color: Color(0xFF22C7E8))),
    cardTheme: CardThemeData(
      color: dark ? const Color(0xFF0E1730) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0x5522C7E8))),
    ),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await app.load();
  light.value = app.prefs.getBool('light') ?? false;
  runApp(ValueListenableBuilder(
    valueListenable: light,
    builder: (_, l, __) => MaterialApp(title: 'FUNDI', debugShowCheckedModeBanner: false, theme: look(l ? Brightness.light : Brightness.dark), home: const Home()),
  ));
}

void push(BuildContext c, Widget w) => Navigator.push(c, MaterialPageRoute(builder: (_) => w));
void toast(BuildContext c, String t) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));
String label(String ref) => ref.replaceFirst('|', ' · ');

class Home extends StatelessWidget {
  const Home({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: const Text('FUNDI'), actions: [
            IconButton(icon: const Icon(Icons.settings), onPressed: () => push(context, const Settings())),
          ]),
          body: app.sessions.isEmpty
              ? const Center(child: Text('ONE APP. MANY MINDS. ONE ANSWER.\n\nConnect a provider in Settings.', textAlign: TextAlign.center))
              : ListView(children: [
                  for (final s in app.sessions)
                    ListTile(
                      leading: Icon(s['judge'] == null ? Icons.chat : Icons.groups),
                      title: Text(s['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(s['at']),
                      onTap: () => push(context, Chat(s)),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: app.busy ? null : () { app.sessions.remove(s); app.save(); },
                      ),
                    ),
                ]),
          floatingActionButton: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            FloatingActionButton.extended(heroTag: 'c', icon: const Icon(Icons.groups), label: const Text('Council'), onPressed: () => push(context, const Setup(true))),
            const SizedBox(height: 8),
            FloatingActionButton.extended(heroTag: 'n', icon: const Icon(Icons.chat), label: const Text('Chat'), onPressed: () {
              final d = app.prefs.getString('default');
              push(context, app.list('models').contains(d) ? Chat(newSession([d!])) : const Setup(false));
            }),
          ]),
        ),
      );
}

class Setup extends StatefulWidget {
  final bool council;
  const Setup(this.council, {super.key});
  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  final picked = <String>[];
  String? judge;
  String filter = '';
  bool full = false;
  int rounds = 1;

  @override
  void initState() {
    super.initState();
    full = app.prefs.getBool('full') ?? false;
    rounds = app.prefs.getInt('rounds') ?? 1;
    final j = app.prefs.getString('judge') ?? app.prefs.getString('default');
    if (app.list('models').contains(j)) judge = j;
  }

  void start() {
    if (widget.council) {
      app.prefs.setBool('full', full);
      app.prefs.setInt('rounds', rounds);
      app.prefs.setString('judge', judge!);
    }
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => Chat(newSession(picked, judge: widget.council ? judge : null, full: full, rounds: rounds))));
  }

  @override
  Widget build(BuildContext context) {
    final favs = app.list('favs');
    final info = jsonDecode(app.prefs.getString('info') ?? '{}');
    final all = app.list('models').where((m) => m.toLowerCase().contains(filter)).toList();
    final shown = [...all.where(favs.contains), ...all.where((m) => !favs.contains(m))];
    final ready = widget.council ? picked.length > 1 && judge != null : picked.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(widget.council ? 'New Council' : 'Choose a model'), actions: [
        TextButton(onPressed: ready ? start : null, child: const Text('Start')),
      ]),
      body: Column(children: [
        if (widget.council) ...[
          SwitchListTile(title: const Text('Full Council (review and debate)'), subtitle: const Text('Council uses many requests and more quota. Pricing: unknown.'), value: full, onChanged: (v) => setState(() => full = v)),
          if (full) Slider(value: rounds.toDouble(), max: 3, divisions: 3, label: '$rounds debate rounds', onChanged: (v) => setState(() => rounds = v.round())),
          Text('Pick 2–5 models and tap the gavel on one Judge. Requests: ${picked.length * (full ? rounds + 2 : 1) + 1}'),
        ],
        TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search models'), onChanged: (v) => setState(() => filter = v.toLowerCase())),
        Expanded(
          child: ListView.builder(
            itemCount: shown.length,
            itemBuilder: (_, i) {
              final m = shown[i];
              return ListTile(
                selected: picked.contains(m),
                title: Text(label(m)),
                subtitle: Text(info[m] ?? 'Pricing unknown'),
                onLongPress: () {
                  app.prefs.setString('default', m);
                  toast(context, 'Default model set');
                },
                leading: IconButton(icon: Icon(favs.contains(m) ? Icons.star : Icons.star_border), onPressed: () async {
                  await app.setList('favs', favs.contains(m) ? (favs..remove(m)) : [...favs, m]);
                  setState(() {});
                }),
                trailing: widget.council ? IconButton(icon: Icon(Icons.gavel, color: judge == m ? Colors.cyanAccent : Colors.grey), onPressed: () => setState(() => judge = m)) : null,
                onTap: () {
                  if (!widget.council) { picked..clear()..add(m); start(); return; }
                  setState(() { if (!picked.remove(m) && picked.length < 5) picked.add(m); });
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

class Chat extends StatefulWidget {
  final Map session;
  const Chat(this.session, {super.key});
  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final input = TextEditingController();

  void send([String? again]) {
    final q = (again ?? input.text).trim();
    if (q.isEmpty || app.busy) return;
    input.clear();
    app.send(widget.session, q);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final List entries = widget.session['entries'];
          return Scaffold(
            appBar: AppBar(title: Text(widget.session['judge'] == null ? label(widget.session['models'][0]) : 'Council'), actions: [
              if (entries.isEmpty && widget.session['judge'] == null)
                IconButton(icon: const Icon(Icons.swap_horiz), onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const Setup(false)))),
            ]),
            body: SafeArea(
              child: Column(children: [
                Expanded(
                  child: ListView.builder(
                    reverse: true,
                    itemCount: entries.length,
                    itemBuilder: (_, i) {
                      final e = entries[entries.length - 1 - i];
                      final you = e['who'] == 'you';
                      return Card(
                        margin: EdgeInsets.fromLTRB(you ? 48 : 8, 4, 8, 4),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            if (!you) Text([e['stage'], label(e['who'])].where((x) => x != '').join(' — '), style: const TextStyle(color: Colors.cyanAccent)),
                            MarkdownBody(data: e['text'] == '' ? '…' : e['text'], selectable: true),
                            if (e['tokens'] != null) Text(e['tokens'], style: Theme.of(context).textTheme.labelSmall),
                            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                              if (e['ok'] != true) TextButton(onPressed: app.busy ? null : () => send(entries.lastWhere((x) => x['who'] == 'you')['text']), child: const Text('Ask again')),
                              IconButton(icon: const Icon(Icons.copy, size: 16), onPressed: () => Clipboard.setData(ClipboardData(text: e['text']))),
                            ]),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
                if (app.busy) const LinearProgressIndicator(),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    Expanded(child: TextField(controller: input, minLines: 1, maxLines: 5, decoration: const InputDecoration(hintText: 'Ask…', border: OutlineInputBorder()))),
                    IconButton(icon: Icon(app.busy ? Icons.stop : Icons.send), onPressed: app.busy ? app.stop : send),
                  ]),
                ),
              ]),
            ),
          );
        },
      );
}

class Settings extends StatelessWidget {
  const Settings({super.key});

  Future<void> edit(BuildContext context, Provider p) async {
    final key = TextEditingController();
    final action = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(p.name),
        content: TextField(controller: key, obscureText: true, decoration: const InputDecoration(labelText: 'API key (blank = retest saved key)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, 'remove'), child: const Text('Remove')),
          TextButton(onPressed: () => Navigator.pop(d, 'add'), child: const Text('Add model ID')),
          FilledButton(onPressed: () => Navigator.pop(d, 'test'), child: const Text('Save and test')),
        ],
      ),
    );
    if (action == null || !context.mounted) return;
    try {
      if (action == 'remove') {
        await app.disconnect(p);
        if (p.id.startsWith('c_')) {
          providers.remove(p);
          await app.setList('custom', app.list('custom').where((c) => jsonDecode(c)['id'] != p.id).toList());
        }
        return;
      }
      final typed = key.text.trim();
      final k = typed.isEmpty ? await app.vault.read(key: p.id) : typed;
      if (k == null) throw 'Enter an API key first';
      final n = await app.connect(p, k);
      if (context.mounted) toast(context, 'Connected: $n models');
    } catch (e) {
      if (context.mounted) toast(context, '$e');
    }
    if (action == 'add' && context.mounted) manual(context, p);
  }

  void custom(BuildContext context) {
    final name = TextEditingController(), url = TextEditingController();
    showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Custom provider'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
          TextField(controller: url, decoration: const InputDecoration(labelText: 'Base URL (https://…/v1)')),
        ]),
        actions: [
          FilledButton(
            onPressed: () {
              final base = url.text.trim().replaceAll(RegExp(r'/+$'), '');
              if (name.text.trim().isEmpty || !base.startsWith('https://')) return;
              app.addCustom(name.text.trim(), base);
              Navigator.pop(d);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  void manual(BuildContext context, Provider p) => showDialog(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Exact model ID'),
          content: TextField(onSubmitted: (v) {
            if (v.trim().isNotEmpty) app.setList('models', {...app.list('models'), '${p.id}|${v.trim()}'}.toList());
            Navigator.pop(d);
          }),
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: const Text('Providers')),
          body: ListView(children: [
            for (final p in providers)
              ListTile(
                title: Text(p.name),
                subtitle: Text('${app.list('models').where((m) => m.startsWith('${p.id}|')).length} models'),
                trailing: const Icon(Icons.key),
                onTap: () => edit(context, p),
              ),
            ListTile(leading: const Icon(Icons.add), title: const Text('Add OpenAI-compatible provider'), onTap: () => custom(context)),
            ListTile(
              title: const Text('Max response tokens'),
              trailing: DropdownButton<int>(
                value: app.prefs.getInt('max') ?? 0,
                items: [for (final v in [0, 1024, 2048, 4096, 8192]) DropdownMenuItem(value: v, child: Text(v == 0 ? 'Default' : '$v'))],
                onChanged: (v) async { v == 0 ? await app.prefs.remove('max') : await app.prefs.setInt('max', v!); app.save(); },
              ),
            ),
            ListTile(
              title: const Text('Temperature'),
              trailing: DropdownButton<double>(
                value: app.prefs.getDouble('temp') ?? -1,
                items: [for (final v in [-1.0, 0.0, 0.3, 0.7, 1.0]) DropdownMenuItem(value: v, child: Text(v < 0 ? 'Default' : '$v'))],
                onChanged: (v) async { v! < 0 ? await app.prefs.remove('temp') : await app.prefs.setDouble('temp', v); app.save(); },
              ),
            ),
            SwitchListTile(title: const Text('Light theme'), value: light.value, onChanged: (v) { light.value = v; app.prefs.setBool('light', v); app.save(); }),
            ListTile(title: const Text('Default model'), subtitle: Text(app.prefs.getString('default') ?? 'Long-press a model in the list to set one'), onTap: () async { await app.prefs.remove('default'); app.save(); }),
            ListTile(title: const Text('Tokens reported'), trailing: Text('${app.prefs.getInt('tokIn') ?? 0} in · ${app.prefs.getInt('tokOut') ?? 0} out')),
            ListTile(title: const Text('Requests sent'), trailing: Text('${app.prefs.getInt('requests') ?? 0}')),
            const ListTile(title: Text('FUNDI 0.2.0'), subtitle: Text('Keys are kept in Android secure storage, but no key on a device is completely safe.')),
          ]),
        ),
      );
}
