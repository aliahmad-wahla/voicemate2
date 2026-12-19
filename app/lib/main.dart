import 'package:flutter/material.dart';

import 'app_state.dart';
import 'screens/assistant_screen.dart';
import 'screens/federated_screen.dart';
import 'screens/history_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VoiceMateApp());
}

class VoiceMateApp extends StatelessWidget {
  const VoiceMateApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VoiceMate',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F46E5)),
      ),
      home: const Bootstrap(),
    );
  }
}

class Bootstrap extends StatefulWidget {
  const Bootstrap({super.key});

  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> {
  String? error;

  @override
  void initState() {
    super.initState();
    app.init().then((_) {
      if (mounted) setState(() {});
    }).catchError((Object e) {
      if (mounted) setState(() => error = '$e');
    });
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Startup error: $error'))));
    }
    if (!app.ready) {
      return const Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Preparing on-device model…'),
          ]),
        ),
      );
    }
    return const HomeShell();
  }
}

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  static const _titles = ['VoiceMate', 'History', 'Federated learning'];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: app.tab,
      builder: (context, i, _) => Scaffold(
        appBar: AppBar(title: Text(_titles[i]), centerTitle: true),
        body: IndexedStack(index: i, children: const [
          AssistantScreen(),
          HistoryScreen(),
          FederatedScreen(),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: i,
          onDestinationSelected: (v) => app.tab.value = v,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.mic_none), selectedIcon: Icon(Icons.mic), label: 'Assistant'),
            NavigationDestination(icon: Icon(Icons.history), label: 'History'),
            NavigationDestination(icon: Icon(Icons.hub_outlined), selectedIcon: Icon(Icons.hub), label: 'Federated'),
          ],
        ),
      ),
    );
  }
}
