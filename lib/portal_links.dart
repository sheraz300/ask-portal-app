const _override = String.fromEnvironment('PORTAL_URL');

final portalHome = Uri.parse(
  _override.isEmpty ? 'https://askic-portal.web.app/' : _override,
);

bool isPortalPage(Uri uri) =>
    uri.scheme == portalHome.scheme &&
    uri.host == portalHome.host &&
    uri.port == portalHome.port &&
    uri.userInfo.isEmpty;

bool isInlineResource(Uri uri) =>
    const {'blob', 'data', 'about'}.contains(uri.scheme);

bool canOpenExternally(Uri uri) =>
    const {'tel', 'mailto', 'sms', 'whatsapp', 'geo'}.contains(uri.scheme) ||
    (uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty) ||
    (uri.scheme == 'intent' && uri.toString().contains('whatsapp'));
