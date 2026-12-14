import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  Future<void> _signIn(BuildContext context) async {
    try {
      // google_sign_in パッケージを使わず、Firebase の標準機能で Google ログインする
      await FirebaseAuth.instance.signInWithProvider(GoogleAuthProvider());
    } on FirebaseAuthException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ログインできませんでした：${e.message}')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('話すだけ日報', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text('仕事の終わりに60秒話すだけで、日報になります'),
              const SizedBox(height: 32),
              FilledButton.icon(
                onPressed: () => _signIn(context),
                icon: const Icon(Icons.login),
                label: const Text('Google でログイン'),
              ),
            ],
          ),
        ),
      );
}
