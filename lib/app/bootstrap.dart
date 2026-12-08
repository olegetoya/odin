import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/persistence/database.dart';

import '../features/tasks/task_repository.dart';
import '../features/trackers/tracker_repository.dart';
import 'obsidian.dart';
import 'layout.dart';
import 'shell.dart';

Future<void> launchOdin(Environment environment) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    await const MethodChannel('odin/window')
        .invokeMethod<void>('configurePlacement', environment.name);
  }
  runApp(Bootstrap(environment));
}

class Bootstrap extends StatefulWidget {
  const Bootstrap(this.environment, {super.key});
  final Environment environment;
  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> {
  late final environment = appFlavor == null
      ? widget.environment
      : Environment.values.byName(appFlavor!);
  late final db = OdinDatabase.open(environment);
  late Future<Map<String, int>> loading = db.preferences();
  late final tasks = TaskRepository(db);
  late final trackers = TrackerRepository(db);
  DateTime today = DateTime.now();
  Timer? dayClock;

  @override
  void initState() {
    super.initState();
    dayClock = Timer.periodic(const Duration(seconds: 30), (_) {
      final current = DateTime.now();
      if (current.minute != today.minute ||
          current.hour != today.hour ||
          current.day != today.day) {
        setState(() => today = current);
      }
    });
  }

  @override
  void dispose() {
    dayClock?.cancel();
    db.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, int>>(
    future: loading,
    builder: (context, result) {
      if (result.hasData) {
        return OdinApp(
          environment: environment,
          today: today,
          tasks: tasks,
          trackers: trackers,
          preferences: result.data!,
          save: db.save,
        );
      }
      final accent = Color(accents['Emerald']!);
      return MaterialApp(
        scrollBehavior: const OdinScrollBehavior(),
        debugShowCheckedModeBanner: false,
        theme: obsidian(accent, false),
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OrbitLogo(accent, size: 76),
                const SizedBox(height: 16),
                const Text(
                  'ODIN',
                  style: TextStyle(letterSpacing: 6, fontSize: 21),
                ),
                if (result.hasError) ...[
                  const SizedBox(height: 24),
                  const Text('Local storage could not be opened.'),
                  TextButton(
                    onPressed: () => setState(() => loading = db.preferences()),
                    child: const Text('Retry'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
