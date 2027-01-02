/// A release build has to be told its server. Without
/// `--dart-define=API_BASE_URL=...` it does not compile; before, it quietly
/// used production. Debug runs and tests keep the default below.
class ReleaseNeedsAddress {
  const ReleaseNeedsAddress()
    : assert(
        !const bool.fromEnvironment('dart.vm.product') ||
            const String.fromEnvironment('API_BASE_URL') != '',
        'No server address. Build with cf-build.sh, or add '
        '--dart-define=API_BASE_URL=https://<host>',
      );
}

const releaseNeedsAddress = ReleaseNeedsAddress();

class Env {
  static const String production = 'https://api.vistarlogitek.com/api/v1/gate';

  /// The server this build talks to, for example:
  ///   --dart-define=API_BASE_URL=https://uat-api.vistarlogitek.com
  /// A debug run without it uses production; a release build refuses.
  static final String baseUrl =
      addressFrom(const String.fromEnvironment('API_BASE_URL'));

  static String addressFrom(String given) {
    var address = given.trim().replaceFirst(RegExp(r'/+$'), '');
    if (address.isEmpty) return production;
    if (!address.contains('://')) address = 'https://$address';
    return Uri.parse(address).path.isEmpty ? '$address/api/v1/gate' : address;
  }

  /// The name of the server when it is not production, else null.
  static String? get testServer => testServerOf(baseUrl);
  static String? testServerOf(String address) =>
      address == production ? null : Uri.parse(address).authority;

  /// Admin-only backdated gate entries.
  ///
  /// OFF until the business asks for it. Flip to true and rebuild to show the
  /// "Gate Entry Date & Time" control on the create form.
  ///
  /// The server has its own switch — GATE_ALLOW_BACKDATED_ENTRY — and BOTH
  /// must be on. This one only hides the field; the server is what actually
  /// refuses a backdated timestamp, so turning this on alone changes nothing.
  static const bool enableBackdatedGateEntry = true;
}
