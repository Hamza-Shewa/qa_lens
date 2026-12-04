import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'demo_api.dart';

/// Three named screens, so a capture on the last one has the route
/// `/login/home/ads/ad`.
class DemoApp extends StatelessWidget {
  const DemoApp({super.key, required this.api});

  final DemoApi api;

  @override
  Widget build(BuildContext context) {
    final dio = Dio(BaseOptions(baseUrl: '${api.baseUrl}'));
    return MaterialApp(
      title: 'Souq Demo',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF0F766E)),
      onGenerateInitialRoutes: (_) => [
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/login'),
          builder: (_) => LoginPage(dio: dio),
        ),
      ],
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => switch (settings.name) {
          '/home' => HomePage(dio: dio),
          '/ads/ad' => AdPage(api: api, id: settings.arguments! as int),
          _ => LoginPage(dio: dio),
        },
      ),
    );
  }
}

/// Signs in with Dio. The request carries a password and the response a
/// token: both are masked in the capture.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.dio});

  final Dio dio;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _user = TextEditingController(text: 'qa.tester');
  final _password = TextEditingController(text: 'demo-password');
  bool _busy = false;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() => _busy = true);
    try {
      await widget.dio.post<Object?>('/api/login', data: {'username': _user.text, 'password': _password.text});
      if (mounted) await Navigator.of(context).pushNamed('/home');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sign in')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        TextField(
          controller: _user,
          decoration: const InputDecoration(labelText: 'Username'),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Password'),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: _busy ? null : _signIn, child: const Text('Sign in')),
      ],
    ),
  );
}

/// Lists ads with Dio.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.dio});

  final Dio dio;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final _ads = widget.dio
      .get<Map<String, dynamic>>('/api/ads')
      .then((r) => (r.data!['items'] as List).cast<Map<String, dynamic>>());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Latest ads')),
    body: FutureBuilder(
      future: _ads,
      builder: (context, snapshot) {
        final ads = snapshot.data;
        if (ads == null) return const Center(child: CircularProgressIndicator());
        return ListView.separated(
          itemCount: ads.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) => ListTile(
            title: Text('${ads[i]['title']}'),
            subtitle: Text('${ads[i]['price']} ${ads[i]['currency']} · ${ads[i]['city']}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).pushNamed('/ads/ad', arguments: ads[i]['id']),
          ),
        );
      },
    ),
  );
}

/// Loads one ad with package:http, and carries three planted bugs: the
/// view counter call fails and is fired twice, the price row overflows, and
/// "Report ad" throws.
class AdPage extends StatefulWidget {
  const AdPage({super.key, required this.api, required this.id});

  final DemoApi api;
  final int id;

  @override
  State<AdPage> createState() => _AdPageState();
}

class _AdPageState extends State<AdPage> {
  final _client = http.Client();
  late final Future<Map<String, dynamic>> _ad = _load();

  Future<Map<String, dynamic>> _load() async {
    final base = widget.api.baseUrl;
    final response = await _client.get(base.resolve('/api/ads/${widget.id}?lang=en&include=seller'));
    // Bug: counted twice, once here and once more by a listener.
    for (var i = 0; i < 2; i++) {
      await _client.post(base.resolve('/api/ads/${widget.id}/view'), body: '{"source":"list"}');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ad')),
    body: FutureBuilder(
      future: _ad,
      builder: (context, snapshot) {
        final ad = snapshot.data;
        if (ad == null) return const Center(child: CircularProgressIndicator());
        final text = Theme.of(context).textTheme;
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('${ad['title']}', style: text.headlineSmall),
            const SizedBox(height: 12),
            // Bug: no Expanded, so a long price overflows on phones.
            Row(
              children: [
                Text('Price', style: text.titleMedium),
                const SizedBox(width: 16),
                Text(
                  '${ad['price']} ${ad['currency']} · negotiable · delivery included · warranty until 2027',
                  style: text.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('${ad['description']}'),
            const SizedBox(height: 24),
            OutlinedButton(
              // Bug: the report form was never wired up.
              onPressed: () => throw StateError('Report form is not registered for ad ${widget.id}'),
              child: const Text('Report ad'),
            ),
          ],
        );
      },
    ),
  );
}
