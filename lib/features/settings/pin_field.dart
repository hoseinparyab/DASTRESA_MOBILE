import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Large, accessible 4-digit PIN field used by onboarding, the settings gate,
/// and the caregiver lock.
class PinField extends StatelessWidget {
  const PinField({
    super.key,
    required this.label,
    this.controller,
    this.onChanged,
    this.autofocus = false,
    this.onSubmitted,
    this.semanticLabel,
  });

  final String label;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: semanticLabel ?? label,
      textField: true,
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        obscureText: true,
        obscuringCharacter: '●',
        enableSuggestions: false,
        autocorrect: false,
        enableIMEPersonalizedLearning: false,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        maxLength: 4,
        style: theme.textTheme.headlineMedium?.copyWith(
          letterSpacing: 16,
          fontWeight: FontWeight.w700,
        ),
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(4),
        ],
        decoration: InputDecoration(
          labelText: label,
          counterText: '',
          hintText: '••••',
        ),
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      ),
    );
  }
}
