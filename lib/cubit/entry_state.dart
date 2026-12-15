part of 'entry_cubit.dart';

@immutable
abstract class EntryState {}

class EntryInitial extends EntryState {}

class EntryLoaded extends EntryState {
  final EditEntryViewModel entry;

  /// Changes when the entry is loaded again from the vault while it is open, so the editor starts again from the new
  /// values. Its fields keep the text they were created with, which suits every other change: those come from them.
  final int generation;

  EntryLoaded(this.entry, this.generation);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is EntryLoaded && other.entry == entry && other.generation == generation;
  }

  @override
  int get hashCode => Object.hash(entry, generation);
}
