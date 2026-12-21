/// The app's own URL scheme. Same string as CFBundleURLSchemes in
/// ios/Runner/Info.plist and the VIEW intent-filter in AndroidManifest.xml.
const String appUrlScheme = 'mythoslive';

/// Where a mythoslive:// link should really go, or null when [uri] needs no
/// rewriting.
///
/// The router matches on the path alone, and in mythoslive://c/zeus the "c"
/// is the URL's host, leaving a path of /zeus that names no screen. Folding
/// the host back into the path makes the scheme link land exactly where its
/// web twin https://chat.deeploveechoes.com/c/zeus does.
///
/// https links (universal links and App Links) need nothing: their path is
/// already /c/zeus.
String? deepLinkRedirect(Uri uri) {
  if (uri.scheme != appUrlScheme || uri.host.isEmpty) return null;
  final path = uri.path == '/' ? '' : uri.path;
  return Uri(
    path: '/${uri.host}$path',
    query: uri.hasQuery ? uri.query : null,
  ).toString();
}
