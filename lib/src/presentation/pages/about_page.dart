import 'dart:io';

import 'package:flutter/material.dart';
import 'package:neo_qbank/src/presentation/widgets/page_frame.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'About NEO-QBANK',
      subtitle:
          'An independent, private, offline-first medical study workspace.',
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              children: [
                Container(
                  width: 86,
                  height: 86,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    color: const Color(0xFF02050B),
                    boxShadow: [
                      BoxShadow(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: .28),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/branding/neo_qbank_neon_icon.png',
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 18),
                Text('NEO-QBANK',
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 5),
                const Text('Version 0.7.6 · Private study runtime'),
                const SizedBox(height: 22),
                const Text(
                  'QBank questions and media remain local and are never included in the source repository. If you connect a private video gateway, videos can stream from your cloud account. Study progress sync remains separate and encrypted.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
        if (Platform.isIOS) ...[
          const SizedBox(height: 18),
          Card(
            color: Theme.of(context)
                .colorScheme
                .tertiaryContainer
                .withValues(alpha: .42),
            child: const Padding(
              padding: EdgeInsets.all(22),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.verified_user_outlined),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Keep this private iPhone build available',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        SizedBox(height: 7),
                        Text(
                          'A free Apple signature lasts 7 days. Before it expires, reinstall or auto-refresh the same IPA through Sideloadly using the same Apple Account and bundle ID. Install over NEO-QBANK—do not delete it—so local content and settings remain.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Current guarantees',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 14),
                const _Guarantee(
                    icon: Icons.wifi_off_rounded,
                    text:
                        'Questions, images, explanations, notes, and test sessions work offline.'),
                const _Guarantee(
                    icon: Icons.person_off_outlined,
                    text:
                        'No personal profile or email login is required inside NEO-QBANK.'),
                const _Guarantee(
                    icon: Icons.sync_lock_rounded,
                    text:
                        'Progress is encrypted locally before cloud synchronization.'),
                const _Guarantee(
                    icon: Icons.history_rounded,
                    text:
                        'Every submitted attempt is preserved as immutable history.'),
                const _Guarantee(
                    icon: Icons.storage_rounded,
                    text:
                        'Question content and user progress live in separate SQLite databases.'),
                const _Guarantee(
                    icon: Icons.visibility_off_outlined,
                    text:
                        'No advertising, behavioral analytics, or telemetry dependencies.'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Guarantee extends StatelessWidget {
  const _Guarantee({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(child: Text(text))
      ]),
    );
  }
}
