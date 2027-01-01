import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'core/storage/token_storage.dart';

const _url = 'https://sxqjmvyotuextshmjdkj.supabase.co';
const _key = 'sb_publishable_I5z8FN8p-G5yQCeMy_2GaA_JJHVqapb';
const _adminMaxId = 162387878; // только показывает панель, права проверяет RLS

Future<dynamic> _api(String method, String path,
    {Object? body, String? token}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.openUrl(method, Uri.parse('$_url$path'));
    req.headers.set('apikey', _key);
    if (token != null) req.headers.set('Authorization', 'Bearer $token');
    req.headers.set('Prefer',
        method == 'DELETE' ? 'return=representation' : 'return=minimal');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close().timeout(const Duration(seconds: 20));
    final text = await res.transform(utf8.decoder).join();
    final data = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode >= 300) throw data ?? 'Ошибка ${res.statusCode}';
    return data;
  } finally {
    client.close();
  }
}

final _tags = ValueNotifier<(Map<int, List<String>>, Map<int, String>)>(({}, {}));
DateTime? _fetched;

Future<void> natsuRefresh({bool force = false}) async {
  final now = DateTime.now();
  if (!force && _fetched != null && now.difference(_fetched!).inMinutes < 5) return;
  _fetched = now;
  try {
    final b = await _api('GET', '/rest/v1/badges?select=max_user_id,badge') as List;
    final n = await _api('GET', '/rest/v1/usernames?select=max_user_id,username') as List;
    final badges = <int, List<String>>{};
    for (final x in b) {
      (badges[x['max_user_id'] as int] ??= []).add(x['badge'] as String);
    }
    _tags.value = (badges, {
      for (final x in n) x['max_user_id'] as int: x['username'] as String
    });
  } catch (_) {
    // нет сети: повторим позже, имена показываются без бейджиков
  }
}

/// Бейджики рядом с именем. Без ID или без бейджиков ничего не занимает.
class NatsuBadges extends StatelessWidget {
  const NatsuBadges(this.id, {super.key, this.showName = false});
  final int? id;
  final bool showName;

  Widget _pill(String text) => Container(
        margin: const EdgeInsets.only(left: 4),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        constraints: const BoxConstraints(maxWidth: 90),
        decoration: BoxDecoration(
            color: const Color(0xFFF4A6C0),
            borderRadius: BorderRadius.circular(8)),
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.black, fontSize: 10)),
      );

  @override
  Widget build(BuildContext context) {
    if (id == null) return const SizedBox.shrink();
    natsuRefresh();
    return ValueListenableBuilder(
      valueListenable: _tags,
      builder: (context, tags, _) => Row(mainAxisSize: MainAxisSize.min, children: [
        if (showName && tags.$2[id] != null) _pill('@${tags.$2[id]}'),
        for (final b in (tags.$1[id] ?? const <String>[]).take(2)) _pill(b),
      ]),
    );
  }
}

class NatsuNamesScreen extends StatefulWidget {
  const NatsuNamesScreen({super.key});
  @override
  State<NatsuNamesScreen> createState() => _NamesState();
}

class _NamesState extends State<NatsuNamesScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _target = TextEditingController();
  final _badge = TextEditingController();
  int? _id;
  String? _mine, _token;
  List<String> _badges = [];
  bool _loaded = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _run(_load);
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _pass, _target, _badge]) {
      c.dispose();
    }
    super.dispose();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      final m = e is Map ? '${e['message'] ?? e['msg'] ?? e}' : '$e';
      if (e is Map && e['code'] == '23505') {
        _say(m.contains('pkey') ? 'Уже есть' : 'Юзернейм занят');
      } else {
        _say(m);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _load() async {
    _id = await TokenStorage.getActiveAccountId();
    if (_id == null) return;
    final n = await _api(
        'GET', '/rest/v1/usernames?max_user_id=eq.$_id&select=username') as List;
    final b = await _api(
        'GET', '/rest/v1/badges?max_user_id=eq.$_id&select=badge') as List;
    _mine = n.isEmpty ? null : n.first['username'] as String;
    _badges = [for (final x in b) x['badge'] as String];
    _loaded = true;
    await natsuRefresh(force: true);
  }

  Future<void> _claim() async {
    final v = _name.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z][a-z0-9_]{4,31}$').hasMatch(v)) {
      return _say('5–32 символа: a-z, 0-9, _, первая — буква');
    }
    await _api('POST', '/rest/v1/usernames',
        body: {'max_user_id': _id, 'username': v});
    await _load();
  }

  Future<void> _login() async {
    final d = await _api('POST', '/auth/v1/token?grant_type=password',
        body: {'email': _email.text.trim(), 'password': _pass.text});
    _token = d['access_token'] as String;
    _pass.clear();
  }

  /// Цель: MAX ID (цифры) или юзернейм.
  Future<int> _targetId() async {
    final t = _target.text.trim().toLowerCase().replaceFirst('@', '');
    final id = int.tryParse(t);
    if (id != null) return id;
    final r = await _api('GET',
            '/rest/v1/usernames?username=eq.${Uri.encodeQueryComponent(t)}&select=max_user_id')
        as List;
    if (r.isEmpty) throw 'Не найдено';
    return r.first['max_user_id'] as int;
  }

  Future<void> _delete(String path) async {
    final r = await _api('DELETE', path, token: _token) as List;
    _say(r.isEmpty ? 'Ничего не удалено' : 'Удалено');
    await _load();
  }

  Future<void> _deleteName() async => _delete(
      '/rest/v1/usernames?max_user_id=eq.${await _targetId()}');

  Future<void> _addBadge() async {
    await _api('POST', '/rest/v1/badges', token: _token, body: {
      'max_user_id': await _targetId(),
      'badge': _badge.text.trim(),
    });
    _say('Бейджик выдан');
    await _load();
  }

  Future<void> _removeBadge() async => _delete(
      '/rest/v1/badges?max_user_id=eq.${await _targetId()}'
      '&badge=eq.${Uri.encodeQueryComponent(_badge.text.trim())}');

  Widget _field(TextEditingController c, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          obscureText: secret,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _button(String label, Future<void> Function() action) => FilledButton(
      onPressed: _busy ? null : () => _run(action), child: Text(label));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Юзернейм и бейджики')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (_busy) const LinearProgressIndicator(),
          Text('Ваш ID: ${_id ?? '—'}'),
          const SizedBox(height: 12),
          if (!_loaded)
            _button('Обновить', _load)
          else if (_mine != null)
            Text('@$_mine', style: Theme.of(context).textTheme.headlineSmall)
          else ...[
            _field(_name, 'Новый юзернейм'),
            _button('Занять', _claim),
          ],
          Wrap(spacing: 8, children: [for (final b in _badges) Chip(label: Text(b))]),
          if (_id == _adminMaxId) ...[
            const Divider(height: 32),
            if (_token == null) ...[
              _field(_email, 'Email админа'),
              _field(_pass, 'Пароль', secret: true),
              _button('Войти', _login),
            ] else ...[
              _field(_target, 'ID или юзернейм'),
              _button('Удалить юзернейм', _deleteName),
              const SizedBox(height: 16),
              _field(_badge, 'Бейджик'),
              _button('Выдать бейджик', _addBadge),
              _button('Снять бейджик', _removeBadge),
            ],
          ],
        ]),
      );
}
