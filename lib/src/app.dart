import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qynx_qbank/src/application/app_controller.dart';
import 'package:qynx_qbank/src/presentation/home_shell.dart';
import 'package:qynx_qbank/src/presentation/theme.dart';

class QynxQBankApp extends ConsumerStatefulWidget {
  const QynxQBankApp({super.key});

  @override
  ConsumerState<QynxQBankApp> createState() => _QynxQBankAppState();
}

class _QynxQBankAppState extends ConsumerState<QynxQBankApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      ref.read(appControllerProvider.notifier).lockApp();
    } else if (state == AppLifecycleState.resumed) {
      ref.read(appControllerProvider.notifier).handleAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    return MaterialApp(
      title: 'QYNX QBank',
      debugShowCheckedModeBanner: false,
      theme: buildNeoTheme(Brightness.light, state.palette),
      darkTheme: buildNeoTheme(Brightness.dark, state.palette),
      themeMode: state.themeMode,
      home: const AppBootstrap(),
    );
  }
}
