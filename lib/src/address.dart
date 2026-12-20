/// Which addresses players' passwords, tokens and files may go to.
library;

/// The hosts plain http may reach: this computer, for a server run locally.
/// `10.0.2.2` is the Android emulator's name for the computer it runs on.
const localHosts = {'localhost', '127.0.0.1', '::1', '10.0.2.2'};

/// Whether [url] may carry players' passwords, tokens and files: an https
/// address, or an http one on [localHosts].
bool isSafeAddress(Uri url) =>
    url.host.isNotEmpty &&
    (url.isScheme('https') ||
        (url.isScheme('http') && localHosts.contains(url.host.toLowerCase())));

/// [address] as a URL, if it [isSafeAddress]; a [StateError] naming [what]
/// otherwise.
Uri apiAddress(String address, String what) {
  final url = Uri.tryParse(address);
  if (url != null && isSafeAddress(url)) return url;
  throw StateError(
    '$what\'s address, "$address", isn\'t an https:// address. Players\' '
    'passwords and tokens go only over https: plain http only to this '
    'computer (localhost), for testing.',
  );
}
