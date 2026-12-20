/// The running app's details on the web — not exported.
///
/// The web sends the API key alone (its browser sends its own `Origin`),
/// so nothing is read here, and `package_info_plus` stays out of web and
/// WASM builds.
library;

/// Nothing to read on the web: an empty name and signature.
Future<({String packageName, String buildSignature})> readAppInfo() async =>
    (packageName: '', buildSignature: '');
