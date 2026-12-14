import 'package:flutter/material.dart';

enum TermsKind { terms, privacy }

/// ponytail: 本文は本人が用意する。公開URLができたら、ここを url_launcher でそのページを開く形に変える
class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key, required this.kind});
  final TermsKind kind;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(kind == TermsKind.terms ? '利用規約' : 'プライバシーポリシー')),
        body: const Padding(padding: EdgeInsets.all(24), child: Text('準備中です。')),
      );
}
