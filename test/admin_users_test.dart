// Admin's Users screen: the rows (never a password), the password rule the
// server also applies, and the login details sent to the user.
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/features/admin_users/data/admin_users_repository.dart';

void main() {
  final guard = GateUserRow.fromJson({
    'id': 'u1',
    'name': 'Gopal Guard',
    'email': 'gopal@kb.test',
    'employeeCode': 'EMP101',
    'role': 'gate_security',
    'roleLabel': 'Gate Security',
    'active': true,
    'lastLoginAt': '2026-12-08T10:00:00Z',
    'passwordResetAt': '2026-12-09T05:00:00Z',
    'passwordResetBy': 'Asha Admin',
  });

  test('a row from the server', () {
    expect([guard.name, guard.roleLabel, guard.employeeCode, guard.active], ['Gopal Guard', 'Gate Security', 'EMP101', true]);
    expect(guard.lastLoginAt, DateTime.parse('2026-12-08T10:00:00Z').toLocal());
    expect(guard.passwordResetBy, 'Asha Admin');
    final bare = GateUserRow.fromJson({'id': 'u2', 'name': 'New', 'email': 'n@kb.test', 'role': 'put_away', 'active': false});
    expect([bare.employeeCode, bare.lastLoginAt, bare.roleLabel, bare.active], [null, null, 'put_away', false]);
  });

  test('search: name, email, employee code, role', () {
    expect(guard.matches(''), isTrue);
    expect(guard.matches('gopal'), isTrue);
    expect(guard.matches('emp101'), isTrue);
    expect(guard.matches('security'), isTrue);
    expect(guard.matches('pawan'), isFalse);
  });

  test('the password rule of Change password', () {
    expect(weakPasswordReason('Short#1a'), isNotNull);
    expect(weakPasswordReason('alllower#123'), contains('capital'));
    expect(weakPasswordReason('ALLUPPER#123'), contains('small'));
    expect(weakPasswordReason('NoNumbers#here'), contains('number'));
    expect(weakPasswordReason('NoSpecial1234'), contains('special'));
    expect(weakPasswordReason('Gate#Guard2026'), isNull);
  });

  test('the login details to send', () {
    final m = loginMessage(user: guard, orgCode: 'KB', password: 'Gate#Guard2026');
    expect(m, contains('Login: gopal@kb.test'));
    expect(m, contains('or employee code: EMP101'));
    expect(m, contains('Organisation: KB'));
    expect(m, contains('Password: Gate#Guard2026'));
  });

  test('the add / edit form check', () {
    expect(userFormProblem(name: 'N', email: 'n@kb.test', role: 'put_away'), contains('name'));
    expect(userFormProblem(name: 'Neha', email: 'not-an-email', role: 'put_away'), contains('email'));
    expect(userFormProblem(name: 'Neha', email: 'n@kb.test', role: null), contains('role'));
    expect(userFormProblem(name: ' Neha ', email: ' n@kb.test ', role: 'put_away'), isNull);
  });

  test('the role list matches the server', () {
    expect(kGateRoles.map((r) => r.key), contains('supervisor'));
    expect(kGateRoles.map((r) => r.key), isNot(contains('super_admin')));
  });

  test('delete refused for a login with records: the message is kept', () {
    const e = UserHasRecords('Gopal Guard has records in Gate (gate entries). Switch the login off instead.');
    expect(e.toString(), startsWith('Gopal Guard has records'));
  });
}
