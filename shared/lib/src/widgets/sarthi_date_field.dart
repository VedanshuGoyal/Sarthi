import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'sarthi_text_field.dart';

/// A date the person **types** — `DD/MM/YYYY` on the number pad — with a
/// calendar button as the second way in.
///
/// Typing is the fast path for a date of birth: a calendar grid opens decades
/// away from the answer. The slashes are written for the person, so the eight
/// digits are all they enter; `1/2/2000` typed with separators works too.
///
/// The parent owns the [value]. [onChanged] reports a date as soon as the text
/// is a real calendar day, and `null` while it is unfinished or impossible
/// (31/02). Whether a real date is *acceptable* — too young, in the future —
/// is the parent's rule, shown through [errorText]; [firstDate] and [lastDate]
/// only bound the calendar.
class SarthiDateField extends StatefulWidget {
  const SarthiDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.firstDate,
    required this.lastDate,
    this.initialPickerDate,
    this.hintText = 'DD/MM/YYYY',
    this.errorText,
    this.invalidText,
    this.pickerHelpText,
    this.calendarTooltip,
    this.prefixIcon,
    this.readOnly = false,
    this.textInputAction,
    this.onSubmitted,
  });

  final String label;

  /// The date shown, or null for an empty or unfinished field.
  final DateTime? value;

  /// Called with the typed or picked date; null while the text isn't one.
  final ValueChanged<DateTime?> onChanged;

  /// The calendar's bounds. Typed dates outside them are still reported.
  final DateTime firstDate;
  final DateTime lastDate;

  /// Where the calendar opens when [value] is null. Defaults to [lastDate].
  final DateTime? initialPickerDate;

  final String hintText;

  /// The parent's verdict on the date, shown beneath the field.
  final String? errorText;

  /// Shown when eight digits are in but they aren't a calendar day. It takes
  /// the place of [errorText], which can only be about a date that exists.
  final String? invalidText;

  /// The calendar dialog's heading.
  final String? pickerHelpText;

  /// The calendar button's label for screen readers and long-press.
  final String? calendarTooltip;

  final Widget? prefixIcon;

  /// Shows the date but takes no input and offers no calendar.
  final bool readOnly;

  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  /// `DD/MM/YYYY`, zero padded — the text the field shows for [date].
  static String format(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/'
        '${date.year.toString().padLeft(4, '0')}';
  }

  /// The date a finished `DD/MM/YYYY` text names, or null if the text is
  /// unfinished or names a day that doesn't exist.
  static DateTime? parse(String text) {
    final match = _complete.firstMatch(text);
    if (match == null) return null;
    final day = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final year = int.parse(match.group(3)!);
    final date = DateTime(year, month, day);
    // DateTime rolls 31/02 over into March; only an exact round trip is real.
    final real = date.year == year && date.month == month && date.day == day;
    return real ? date : null;
  }

  static final RegExp _complete = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$');

  @override
  State<SarthiDateField> createState() => _SarthiDateFieldState();
}

class _SarthiDateFieldState extends State<SarthiDateField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value == null ? '' : SarthiDateField.format(widget.value!),
  );

  /// Eight digits are in and they aren't a calendar day.
  bool _impossible = false;

  /// What the parent was last told. Compared against this, not [widget.value]:
  /// a parent that takes the date without rebuilding leaves that prop stale.
  late DateTime? _reported = widget.value;

  @override
  void didUpdateWidget(SarthiDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow the parent only when it disagrees with what is typed, so the
    // text under the person's thumb is never rewritten mid-entry.
    if (widget.value != SarthiDateField.parse(_controller.text)) {
      final value = widget.value;
      _controller.text = value == null ? '' : SarthiDateField.format(value);
      _impossible = false;
      _reported = value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTyped(String text) {
    final date = SarthiDateField.parse(text);
    final impossible = date == null && text.length == _fullLength;
    if (impossible != _impossible) setState(() => _impossible = impossible);
    _report(date);
  }

  void _report(DateTime? date) {
    if (date == _reported) return;
    _reported = date;
    widget.onChanged(date);
  }

  Future<void> _openCalendar() async {
    final first = widget.firstDate;
    final last = widget.lastDate;
    var initial = _reported ?? widget.initialPickerDate ?? last;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: widget.pickerHelpText,
    );
    if (picked == null || !mounted) return;
    _controller.text = SarthiDateField.format(picked);
    if (_impossible) setState(() => _impossible = false);
    _report(picked);
  }

  static const int _fullLength = 10;

  @override
  Widget build(BuildContext context) {
    return SarthiTextField(
      label: widget.label,
      controller: _controller,
      hintText: widget.hintText,
      keyboardType: TextInputType.number,
      textInputAction: widget.textInputAction,
      inputFormatters: const [SarthiDateInputFormatter()],
      readOnly: widget.readOnly,
      onChanged: _onTyped,
      onSubmitted: widget.onSubmitted,
      errorText: _impossible
          ? (widget.invalidText ?? widget.errorText)
          : widget.errorText,
      prefixIcon: widget.prefixIcon,
      suffixIcon: widget.readOnly
          ? null
          : IconButton(
              onPressed: _openCalendar,
              tooltip:
                  widget.calendarTooltip ??
                  MaterialLocalizations.of(context).datePickerHelpText,
              icon: const Icon(Icons.calendar_today_outlined),
            ),
    );
  }
}

/// Shapes whatever is typed into `DD/MM/YYYY`.
///
/// - Only digits are kept; a slash appears before the third and fifth digit,
///   so backspace never gets stuck behind one.
/// - A separator typed after a single digit (`1/`, `1-`, `1.`, `1 `) pads it:
///   `01`.
/// - A first digit that can't start a two-digit day or month (`4`–`9` for the
///   day, `2`–`9` for the month) is padded as it is typed: `7` → `07`.
class SarthiDateInputFormatter extends TextInputFormatter {
  const SarthiDateInputFormatter();

  /// Digits in the day, month and year.
  static const List<int> _lengths = [2, 2, 4];

  /// What people type between the parts: `/`, `-`, `.` and space.
  static const Set<int> _separators = {0x2F, 0x2D, 0x2E, 0x20};

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    // Padding is for typing forward; while deleting it would fight the person.
    final inserting = raw.length > oldValue.text.length;
    final caret = newValue.selection.baseOffset;

    final parts = ['', '', ''];
    var part = 0;
    // How many digits of the result sit before the caret.
    var digitsBeforeCaret = 0;

    for (var i = 0; i < raw.length && part < parts.length; i++) {
      final unit = raw.codeUnitAt(i);
      final isDigit = unit >= 0x30 && unit <= 0x39;
      final beforeCaret = caret < 0 || i < caret;

      if (!isDigit) {
        // Anything that is neither a digit nor a separator is not part of a
        // date at all.
        if (!_separators.contains(unit)) continue;
        // A typed separator closes a one-digit day or month as `0d`.
        if (part < 2 && parts[part].length == 1 && inserting) {
          parts[part] = '0${parts[part]}';
          if (beforeCaret) digitsBeforeCaret++;
          part++;
        } else if (parts[part].length == _lengths[part]) {
          part++;
        }
        continue;
      }

      if (parts[part].length == _lengths[part]) {
        part++;
        if (part == parts.length) break;
      }
      parts[part] += raw[i];
      if (beforeCaret) digitsBeforeCaret++;

      if (inserting && part < 2 && parts[part].length == 1) {
        final digit = unit - 0x30;
        final cannotLead = part == 0 ? digit > 3 : digit > 1;
        if (cannotLead) {
          parts[part] = '0${parts[part]}';
          if (beforeCaret) digitsBeforeCaret++;
        }
      }
    }

    final text = [
      for (final p in parts)
        if (p.isNotEmpty) p,
    ].join('/');

    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: caret < 0 || caret >= raw.length
            ? text.length
            : _offsetAfterDigits(text, digitsBeforeCaret),
      ),
    );
  }

  /// The offset in [text] just past its first [count] digits.
  static int _offsetAfterDigits(String text, int count) {
    if (count <= 0) return 0;
    var seen = 0;
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit >= 0x30 && unit <= 0x39 && ++seen == count) return i + 1;
    }
    return text.length;
  }
}
