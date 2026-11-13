import 'package:url_launcher/url_launcher.dart';

import 'portal_window.dart';

PortalWindow openPortalWindow({bool sameTab = false}) => ExternalBrowserPortalWindow();

// Native apps are not at a web origin so the account site returns to its default host
String? currentReturnOrigin() => null;

class ExternalBrowserPortalWindow implements PortalWindow {
  @override
  bool get isBlocked => false;

  @override
  Future<bool> navigate(Uri url) async {
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } on Exception {
      return false;
    }
  }

  @override
  void close() {}
}
