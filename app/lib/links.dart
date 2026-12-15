import 'package:url_launcher/url_launcher.dart';

enum TermsKind { terms, privacy }

/// 利用規約・プライバシーポリシー（Firebase Hosting で公開。元は hosting/public/）
Future<void> openTerms(TermsKind kind) => launchUrl(
      Uri.parse('https://hanasu-nippo.web.app/${kind == TermsKind.terms ? 'terms' : 'privacy'}.html'),
      mode: LaunchMode.inAppBrowserView,
    );
