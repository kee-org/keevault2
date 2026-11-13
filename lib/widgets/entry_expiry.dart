import 'package:jiffy/jiffy.dart';
import 'package:material_ui/material_ui.dart';

import '../config/platform.dart';
import '../generated/l10n.dart';

/// The "Expires at" row of the entry details. Shows "Never" when the entry does not expire, otherwise the local date
/// and time. Tapping it picks a date and then a time. [onChanged] receives the new expiry instant in UTC, or null to
/// turn expiry off.
class EntryExpiryRow extends StatelessWidget {
  const EntryExpiryRow({super.key, required this.expires, required this.expiryTime, required this.onChanged});

  final bool expires;

  /// The stored instant (UTC), kept even when [expires] is false so the pickers start from it.
  final DateTime? expiryTime;

  final ValueChanged<DateTime?> onChanged;

  static final DateTime _firstPickable = DateTime(1900);
  static final DateTime _lastPickable = DateTime(2200);

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final local = expires ? expiryTime?.toLocal() : null;
    return Row(
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0), child: Text(str.detExpires)),
        Flexible(
          child: TextButton(
            onPressed: () => _pick(context),
            child: Text(
              local == null ? str.detExpiresNever : Jiffy.parseFromDateTime(local).yMMMdjm,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (local != null)
          IconButton(tooltip: str.detExpiresClear, icon: const Icon(Icons.clear), onPressed: () => onChanged(null)),
      ],
    );
  }

  Future<void> _pick(BuildContext context) async {
    // A non-expiring entry still carries a stored expiry instant (often a years-old default), so only start from it
    // when expiry is actually on.
    final stored = expires ? expiryTime?.toLocal() : null;
    final initial = stored ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _clamp(initial),
      firstDate: _firstPickable,
      lastDate: _lastPickable,
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      initialEntryMode: KeeVaultPlatform.isMobile ? TimePickerEntryMode.dial : TimePickerEntryMode.input,
    );
    if (time == null) return;
    // The time picker has minute precision. Keep the seconds of an existing expiry so that an unchanged minute stays
    // the same instant.
    final local = DateTime(date.year, date.month, date.day, time.hour, time.minute, stored?.second ?? 0);
    onChanged(local.toUtc());
  }

  static DateTime _clamp(DateTime d) => d.isBefore(_firstPickable)
      ? _firstPickable
      : d.isAfter(_lastPickable)
      ? _lastPickable
      : d;
}
