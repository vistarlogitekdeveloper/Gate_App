import 'user_role.dart';
import '../../features/auth/domain/models/organization.dart';
import '../../features/auth/domain/models/user.dart';

sealed class SessionState {
  const SessionState();
}

class SessionLoading extends SessionState {
  const SessionLoading();
}

/// The saved session is being checked with the server. Everything waits for it
/// as for any [SessionLoading]; SessionCheck shows instead of the app.
class SessionRestoring extends SessionLoading {
  const SessionRestoring({this.unreachable = false});

  /// The server did not answer. The session is kept, and asked for again.
  final bool unreachable;
}

class Unauthenticated extends SessionState {
  const Unauthenticated();
}

class Authenticated extends SessionState {
  final User user;
  final Organization organization;
  final UserRole role;

  const Authenticated({
    required this.user,
    required this.organization,
    required this.role,
  });

  String get userId => user.id;
  String get fullName => user.fullName;
}
