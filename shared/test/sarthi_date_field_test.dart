import 'package:checks/checks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

/// Types [keys] one at a time through the formatter, as a keyboard would.
String _type(String keys, {String from = ''}) {
  const formatter = SarthiDateInputFormatter();
  var value = TextEditingValue(
    text: from,
    selection: TextSelection.collapsed(offset: from.length),
  );
  for (final key in keys.split('')) {
    final raw = value.text + key;
    value = formatter.formatEditUpdate(
      value,
      TextEditingValue(
        text: raw,
        selection: TextSelection.collapsed(offset: raw.length),
      ),
    );
  }
  return value.text;
}

/// Presses backspace [times] at the end of [text].
String _backspace(String text, {int times = 1}) {
  const formatter = SarthiDateInputFormatter();
  var value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
  for (var i = 0; i < times && value.text.isNotEmpty; i++) {
    final raw = value.text.substring(0, value.text.length - 1);
    value = formatter.formatEditUpdate(
      value,
      TextEditingValue(
        text: raw,
        selection: TextSelection.collapsed(offset: raw.length),
      ),
    );
  }
  return value.text;
}

Widget _host({
  DateTime? value,
  ValueChanged<DateTime?>? onChanged,
  String? errorText,
  bool readOnly = false,
}) {
  return MaterialApp(
    home: Scaffold(
      body: SarthiDateField(
        label: 'Date of birth',
        value: value,
        onChanged: onChanged ?? (_) {},
        firstDate: DateTime(1900),
        lastDate: DateTime(2026, 12, 3),
        initialPickerDate: DateTime(2000, 6, 15),
        errorText: errorText,
        invalidText: 'Enter a real date',
        calendarTooltip: 'Open calendar',
        readOnly: readOnly,
      ),
    ),
  );
}

void main() {
  group('SarthiDateInputFormatter', () {
    test('eight digits become DD/MM/YYYY', () {
      check(_type('12012000')).equals('12/01/2000');
    });

    test('a slash shows only once the next digit is typed', () {
      check(_type('12')).equals('12');
      check(_type('120')).equals('12/0');
      check(_type('1201')).equals('12/01');
      check(_type('12012')).equals('12/01/2');
    });

    test('digits past the year are dropped', () {
      check(_type('120120001')).equals('12/01/2000');
    });

    test('letters are ignored', () {
      check(_type('1a2b0c1')).equals('12/01');
    });

    test('typed separators pad a single digit', () {
      check(_type('1/2/2000')).equals('01/02/2000');
      check(_type('1-2-2000')).equals('01/02/2000');
      check(_type('1.2.2000')).equals('01/02/2000');
    });

    test('a typed separator after two digits changes nothing', () {
      check(_type('12/01/2000')).equals('12/01/2000');
    });

    test('a digit that cannot start a day or month is padded', () {
      check(_type('7')).equals('07');
      check(_type('79')).equals('07/09');
      check(_type('792001')).equals('07/09/2001');
      // 3 can start a day (30, 31); 1 can start a month (10–12).
      check(_type('3')).equals('3');
      check(_type('121')).equals('12/1');
    });

    test('backspace walks back through the slashes', () {
      check(_backspace('12/01/2000')).equals('12/01/200');
      check(_backspace('12/01/2')).equals('12/01');
      check(_backspace('12/0')).equals('12');
      check(_backspace('12/01/2000', times: 10)).equals('');
    });

    test('backspace does not re-pad a padded digit', () {
      check(_backspace('07')).equals('0');
    });

    test('a digit typed mid-text keeps the caret beside it', () {
      const formatter = SarthiDateInputFormatter();
      final result = formatter.formatEditUpdate(
        const TextEditingValue(
          text: '1/01/2000',
          selection: TextSelection.collapsed(offset: 1),
        ),
        const TextEditingValue(
          text: '12/01/2000',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      check(result.text).equals('12/01/2000');
      check(result.selection.baseOffset).equals(2);
    });
  });

  group('SarthiDateField.parse / format', () {
    test('round trip', () {
      final date = DateTime(2000, 1, 12);
      check(SarthiDateField.format(date)).equals('12/01/2000');
      check(SarthiDateField.parse('12/01/2000')).equals(date);
    });

    test('unfinished text is not a date', () {
      check(SarthiDateField.parse('')).isNull();
      check(SarthiDateField.parse('12/01')).isNull();
      check(SarthiDateField.parse('12/01/200')).isNull();
    });

    test('days that do not exist are not dates', () {
      check(SarthiDateField.parse('31/02/2000')).isNull();
      check(SarthiDateField.parse('29/02/2001')).isNull();
      check(SarthiDateField.parse('00/01/2000')).isNull();
      check(SarthiDateField.parse('12/13/2000')).isNull();
    });

    test('29 February exists in a leap year', () {
      check(SarthiDateField.parse('29/02/2000')).equals(DateTime(2000, 2, 29));
    });
  });

  group('SarthiDateField', () {
    testWidgets('typing eight digits reports the date', (tester) async {
      final reported = <DateTime?>[];
      await tester.pumpWidget(_host(onChanged: reported.add));

      await tester.enterText(find.byType(TextField), '12012000');
      await tester.pump();

      check(find.text('12/01/2000').evaluate()).isNotEmpty();
      check(reported).deepEquals([DateTime(2000, 1, 12)]);
    });

    testWidgets('it opens on the number pad', (tester) async {
      await tester.pumpWidget(_host());
      final field = tester.widget<TextField>(find.byType(TextField));
      check(field.keyboardType).equals(TextInputType.number);
      check(field.readOnly).isFalse();
    });

    testWidgets('a day that does not exist shows the invalid message', (
      tester,
    ) async {
      final reported = <DateTime?>[];
      await tester.pumpWidget(_host(onChanged: reported.add));

      await tester.enterText(find.byType(TextField), '31022000');
      await tester.pump();

      check(find.text('Enter a real date').evaluate()).isNotEmpty();
      check(reported).isEmpty();
    });

    testWidgets('clearing a typed date reports null', (tester) async {
      DateTime? value = DateTime(2000, 1, 12);
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _host(
            value: value,
            onChanged: (date) => setState(() => value = date),
          ),
        ),
      );
      check(find.text('12/01/2000').evaluate()).isNotEmpty();

      await tester.enterText(find.byType(TextField), '12/01/200');
      await tester.pump();

      check(value).isNull();
      // The unfinished text stays as typed — the parent's null doesn't wipe it.
      check(find.text('12/01/200').evaluate()).isNotEmpty();
    });

    testWidgets("the parent's error shows beneath the field", (tester) async {
      await tester.pumpWidget(
        _host(value: DateTime(2020, 1, 12), errorText: 'Too young'),
      );
      check(find.text('Too young').evaluate()).isNotEmpty();
    });

    testWidgets('a new value from the parent replaces the text', (
      tester,
    ) async {
      await tester.pumpWidget(_host(value: DateTime(2000, 1, 12)));
      await tester.pumpWidget(_host(value: DateTime(1999, 12, 31)));
      check(find.text('31/12/1999').evaluate()).isNotEmpty();
    });

    testWidgets('the calendar button picks a date', (tester) async {
      final reported = <DateTime?>[];
      await tester.pumpWidget(_host(onChanged: reported.add));

      await tester.tap(find.byTooltip('Open calendar'));
      await tester.pumpAndSettle();
      // The calendar opens on initialPickerDate's month.
      check(find.text('June 2000').evaluate()).isNotEmpty();

      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      check(reported).deepEquals([DateTime(2000, 6, 20)]);
      check(find.text('20/06/2000').evaluate()).isNotEmpty();
    });

    testWidgets('read-only shows the date without a calendar button', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(value: DateTime(2000, 1, 12), readOnly: true),
      );
      check(find.text('12/01/2000').evaluate()).isNotEmpty();
      check(find.byTooltip('Open calendar').evaluate()).isEmpty();
      check(tester.widget<TextField>(find.byType(TextField)).readOnly).isTrue();
    });
  });
}
