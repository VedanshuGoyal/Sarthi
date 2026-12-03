import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

import '../../../l10n/l10n.dart';
import '../../language/view/language_switch.dart';
import '../auth_providers.dart';
import '../domain/auth_validators.dart';
import '../view_model/registration_view_model.dart';
import 'consent_checkbox.dart';

/// Step 3 — collect the customer's name, email, and date of birth to create
/// the account. The date of birth is typed (`DD/MM/YYYY`), with a calendar
/// offered beside it.
class ProfileStep extends ConsumerStatefulWidget {
  const ProfileStep({super.key});

  @override
  ConsumerState<ProfileStep> createState() => _ProfileStepState();
}

class _ProfileStepState extends ConsumerState<ProfileStep> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  void _submit() => ref
      .read(registrationViewModelProvider)
      .submitProfile(name: _name.text, email: _email.text);

  /// Which field a server message is about, read from its (English) words;
  /// the app's own validation names its field ([RegistrationViewModel.errorField]).
  static ProfileField? _fieldOf(String message) {
    final error = message.toLowerCase();
    if (error.contains('name')) return ProfileField.name;
    if (error.contains('email')) return ProfileField.email;
    if (error.contains('birth') || error.contains('old')) {
      return ProfileField.dateOfBirth;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(registrationViewModelProvider);
    final l10n = context.l10n;
    final today = DateTime.now();

    // The view model surfaces one error at a time; route it to the field it
    // refers to, falling back to a general message for anything else.
    final errorText = vm.errorText;
    final field =
        vm.errorField ?? (errorText == null ? null : _fieldOf(errorText));
    String? errorFor(ProfileField f) => field == f ? errorText : null;
    final nameError = errorFor(ProfileField.name);
    final emailError = errorFor(ProfileField.email);
    final dobError = errorFor(ProfileField.dateOfBirth);
    final consentError = errorFor(ProfileField.consent);
    final generalError = field == null ? errorText : null;

    return SarthiFormScaffold(
      leading: BackButton(onPressed: vm.isLoading ? null : vm.back),
      actions: const [LanguageMenuButton()],
      title: l10n.authProfileTitle,
      subtitle: l10n.authProfileSubtitle,
      fields: [
        SarthiTextField(
          label: l10n.authFullName,
          controller: _name,
          autofocus: true,
          hintText: l10n.authFullName,
          keyboardType: TextInputType.name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          errorText: nameError,
          prefixIcon: const Icon(Icons.person_outline),
        ),
        const SizedBox(height: 20),
        SarthiTextField(
          label: l10n.authEmail,
          controller: _email,
          hintText: l10n.authEmail,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          errorText: emailError,
          prefixIcon: const Icon(Icons.mail_outline),
        ),
        const SizedBox(height: 20),
        // Typed as DD/MM/YYYY on the number pad; the calendar is the
        // second way in.
        SarthiDateField(
          label: l10n.authDateOfBirth,
          value: vm.dateOfBirth,
          onChanged: vm.onDateOfBirthChanged,
          firstDate: DateTime(1900),
          lastDate: today,
          initialPickerDate: DateTime(
            today.year - AuthValidators.minAge,
            today.month,
            today.day,
          ),
          errorText: dobError,
          invalidText: l10n.authDobInvalid,
          pickerHelpText: l10n.authDateOfBirth,
          calendarTooltip: l10n.authDobCalendar,
          prefixIcon: const Icon(Icons.cake_outlined),
        ),
        const SizedBox(height: 12),
        ConsentCheckbox(
          value: vm.consented,
          onChanged: vm.isLoading ? null : vm.onConsentChanged,
          errorText: consentError,
        ),
        if (generalError != null) ...[
          const SizedBox(height: 16),
          Text(
            generalError,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
      footer: SarthiPrimaryButton(
        label: l10n.authCreateAccount,
        isLoading: vm.isLoading,
        onPressed: _submit,
      ),
    );
  }
}
