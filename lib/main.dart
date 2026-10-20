import 'package:flutter/material.dart';

/// Foundation build: inherited local-content and activation flows stay unreachable
/// until QYNX account authorization, private delivery, and progress are implemented.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const QynxFoundationApp());
}

class QynxFoundationApp extends StatelessWidget {
  const QynxFoundationApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'QYNX QBank',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF256BDB),
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset('assets/branding/qynx_logo.jpg',
                          width: 160, height: 160),
                      const SizedBox(height: 24),
                      const Text('QYNX QBank',
                          style: TextStyle(
                              fontSize: 28, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 12),
                      const Text(
                        'Development build. Account access and the private '
                        'question service are being prepared.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
