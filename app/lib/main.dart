import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'providers.dart';
import 'screens/guide_screen.dart';
import 'screens/shell.dart';
import 'screens/welcome_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // アプリを開いているときに届いた通知も、画面の上に出す（iOS）
  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(alert: true, sound: true);
  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs)], child: const App()));
}

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
        title: '話すだけ日報',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        locale: const Locale('ja'),
        supportedLocales: const [Locale('ja')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ref.watch(authProvider).when(
              // ログインしていなければ「はじめる」。匿名ログインでもログイン扱い。初回だけ始め方ガイド
              data: (user) => user == null
                  ? const WelcomeScreen()
                  : ref.watch(settingsProvider.select((s) => s.guideDone))
                      ? const Shell()
                      : const GuideScreen(),
              loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
              error: (e, _) => Scaffold(body: Center(child: Text('$e'))),
            ),
      );
}
