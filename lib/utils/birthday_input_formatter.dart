import 'package:flutter/services.dart';

/// ⭐ Форматтер для строгого ввода даты рождения ⭐
/// Формат: дд.мм.гггг (10 символов, точки ставятся автоматически).
/// - Ввод только цифр (точки/буквы отбрасываются).
/// - Максимум 8 цифр (дд мм гггг).
/// - Автоточки после дня и месяца.
class BirthdayInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final trimmed = digits.length > 8 ? digits.substring(0, 8) : digits;

    final buf = StringBuffer();
    for (var i = 0; i < trimmed.length; i++) {
      if (i == 2 || i == 4) buf.write('.');
      buf.write(trimmed[i]);
    }

    final formatted = buf.toString();

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}