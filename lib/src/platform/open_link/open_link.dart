import 'open_link_stub.dart' if (dart.library.js_interop) 'open_link_web.dart' as impl;

/// Web: opens [url] in a new tab (on iPhone an App Store link opens the App Store).
/// Elsewhere returns false, and the caller shows the link to copy instead.
bool openLink(String url) => impl.openLink(url);
