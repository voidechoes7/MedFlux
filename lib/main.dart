import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:neo_qbank/src/app.dart';
import 'package:neo_qbank/src/data/cloud_config.dart';
import 'package:media_kit/media_kit.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await Supabase.initialize(
    url: CloudConfig.supabaseUrl,
    publishableKey: CloudConfig.publishableKey,
  );
  runApp(const ProviderScope(child: NeoQBankApp()));
}
