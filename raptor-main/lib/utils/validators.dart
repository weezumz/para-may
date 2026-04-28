/// Shared input validation predicates for auth forms.
class Validators {
  Validators._();

  static bool email(String v) => v.contains('@') && v.contains('.');

  /// Password must be ≥ 8 chars, have upper/lowercase, digit, special char,
  /// and contain no non-ASCII characters (no emojis).
  static bool password(String pwd) {
    if (pwd.length < 8) return false;
    if (!pwd.contains(RegExp(r'[A-Z]'))) return false;
    if (!pwd.contains(RegExp(r'[a-z]'))) return false;
    if (!pwd.contains(RegExp(r'[0-9]'))) return false;
    if (!pwd.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>\-_+=\[\]]'))) return false;
    for (int i = 0; i < pwd.length; i++) {
      if (pwd.codeUnitAt(i) > 127) return false;
    }
    return true;
  }

  /// Username: 4–15 chars, alphanumeric, dots and underscores only.
  static bool username(String v) =>
      RegExp(r'^[a-zA-Z0-9._]{4,15}$').hasMatch(v);
}
