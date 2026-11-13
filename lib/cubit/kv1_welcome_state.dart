part of 'kv1_welcome_cubit.dart';

@immutable
class Kv1WelcomeState {
  const Kv1WelcomeState({required this.signInPending, required this.unlockPending});

  /// Show the notice on the sign-in screen
  final bool signInPending;

  /// Show the message after the next unlock. The introduction to the vault screen waits for it.
  final bool unlockPending;

  @override
  bool operator ==(Object other) =>
      other is Kv1WelcomeState && other.signInPending == signInPending && other.unlockPending == unlockPending;

  @override
  int get hashCode => Object.hash(signInPending, unlockPending);
}
