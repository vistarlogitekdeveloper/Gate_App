class Env {
  static const String production = 'https://api.vistarlogitek.com/api/v1/gate';

  /// The server this build talks to: production, unless the build is given
  /// another one (UAT, or one on this computer):
  ///   --dart-define=API_BASE_URL=https://uat-api.vistarlogitek.com
  /// The live website is built without it.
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
