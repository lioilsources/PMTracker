import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/router.dart';
import 'core/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL'),
    publishableKey: const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    // public unless the backend lives in its own schema of a shared project
    // (docs/pilot-backend.md, "Sdílený projekt").
    postgrestOptions: const PostgrestClientOptions(
      schema: String.fromEnvironment('SUPABASE_SCHEMA', defaultValue: 'public'),
    ),
  );

  runApp(const ProviderScope(child: PMTrackerApp()));
}

class PMTrackerApp extends ConsumerWidget {
  const PMTrackerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'PMTracker',
      theme: appTheme,
      darkTheme: appDarkTheme,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    );
  }
}
