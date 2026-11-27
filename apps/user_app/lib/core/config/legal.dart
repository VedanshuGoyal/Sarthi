import 'package:url_launcher/url_launcher.dart';

/// Opens a legal document; returns whether it could.
typedef LinkOpener = Future<bool> Function(Uri url);

/// Opens [url] in the phone's browser.
Future<bool> openLegalLink(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

/// The legal documents a customer agrees to when they open an account, the
/// version of them the server records with the consent, and the other
/// policies the Account tab links to. matali.in forwards each one to MOJUD's
/// page on mojud.life (scripts/publish-apps.sh).
abstract final class Legal {
  /// Sent as `consentVersion` on registration. Change it whenever the Terms
  /// or the Privacy Policy change, so the server knows who agreed to which.
  static const String consentVersion = '2026-11';

  static final Uri termsUrl = Uri.parse('https://matali.in/terms');
  static final Uri privacyUrl = Uri.parse('https://matali.in/privacy');
  static final Uri refundsUrl = Uri.parse('https://matali.in/refunds');
  static final Uri contactUrl = Uri.parse('https://matali.in/contact');
}
