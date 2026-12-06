/// Israeli license plate formatting.
///
/// The API is queried with digits only ("1234567"). The UI shows dashes:
///  - 7 digits → "123-45-678" style is not standard; Israeli plates use
///    XX-XXX-XX (8 digits) or XXX-XX-XXX (7 digits). We group as:
///    8 digits → "12-345-67", 7 digits → "123-45-67".
class PlateFormatter {
  PlateFormatter._();

  /// Strips everything except digits — use before calling the API.
  static String digitsOnly(String raw) => raw.replaceAll(RegExp(r'\D'), '');

  /// Formats a digits-only plate for display with dashes, the way it is
  /// printed on the plate itself.
  ///
  /// Eight digits are grouped 3-2-3 (`123-45-678`, the format since 2017) and
  /// seven are grouped 2-3-2 (`12-345-67`). Until 12/2026 the two were
  /// swapped, so every plate this app printed was grouped the way no real
  /// plate is.
  static String withDashes(String raw) {
    final d = digitsOnly(raw);
    if (d.length == 8) {
      return '${d.substring(0, 3)}-${d.substring(3, 5)}-${d.substring(5)}';
    }
    if (d.length == 7) {
      return '${d.substring(0, 2)}-${d.substring(2, 5)}-${d.substring(5)}';
    }
    // Unknown length — return as-is.
    return d;
  }

  /// A plate being typed, grouped as far as it goes.
  ///
  /// Up to seven digits it follows the 7-digit grouping (`12-345-6`); the
  /// eighth digit is what tells a new plate from an old one, so the moment it
  /// arrives the whole number re-groups as 3-2-3. Never more than eight digits.
  static String asTyped(String raw) {
    var d = digitsOnly(raw);
    if (d.length > 8) d = d.substring(0, 8);
    if (d.length == 8) return withDashes(d);
    final b = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i == 2 || i == 5) b.write('-');
      b.write(d[i]);
    }
    return b.toString();
  }

  /// The same plate with every digit replaced by an asterisk.
  ///
  /// Sellers routinely tape over the plate before photographing a car, and an
  /// app that prints the number underneath the photo has taken that decision
  /// away from them. The registry data stays — that is what the listing is
  /// for — but the number that identifies the car and its owner to any
  /// stranger does not.
  ///
  /// The dash grouping is kept so it still reads as a plate rather than as a
  /// row of stars, and so the layout does not jump when an owner sees their
  /// own number in full.
  static String masked(String raw) =>
      withDashes(raw).replaceAll(RegExp(r'\d'), '*');
}
