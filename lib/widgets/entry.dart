import 'dart:async';
import 'dart:ui';

import 'package:animations/animations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jiffy/jiffy.dart';
import 'package:kdbx/kdbx.dart';
import 'package:base32/base32.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';

import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/model/field.dart';
import 'package:keevault/uuid_util.dart';
import 'package:keevault/widgets/icon_chooser.dart';
import 'package:keevault/widgets/entry_passkey_section.dart';
import 'package:keevault/widgets/labels.dart';
import 'package:keevault/widgets/password_generator.dart';

import '../colors.dart';
import '../generated/l10n.dart';
import '../config/platform_capabilities.dart';
import '../lock/idle_lock_controller.dart';
import '../otpauth.dart';
import '../permissions.dart';
import '../qr/camera_scanner.dart';
import '../qr/clipboard_image.dart';
import '../qr/qr_image_decoder.dart';
import 'coloured_safe_area_widget.dart';
import 'binaries.dart';
import 'bottom.dart';
import 'color_chooser.dart';
import 'dialog_utils.dart';
import 'entry_developer_info.dart';
import 'entry_expiry.dart';
import 'entry_field.dart';
import 'entry_history.dart';
import 'entry_integration_settings.dart';
import 'group_move_tree.dart';
import 'ssh_agent/entry_ssh_section.dart';

class EntryWidget extends StatelessWidget {
  final Function endEditing;
  final Function? onDelete;
  final Map<KdbxCustomIcon, Image> allCustomIcons;
  final Function(int index) revertTo;
  final Function(int index) deleteAt;
  final bool savingViaAutofill;

  /// Shown in the detail pane of the wider layouts rather than as a route of its own: no safe-area wrapper, no bottom
  /// bar, a close button instead of the route's back button, and a save action in the app bar.
  final bool embedded;

  /// Shown at the top of the screen when [savingViaAutofill]. Explains what will happen and any trust concerns.
  final Widget? autofillSaveHeader;
  const EntryWidget({
    super.key,
    required this.endEditing,
    this.onDelete,
    required this.allCustomIcons,
    required this.revertTo,
    required this.deleteAt,
    required this.savingViaAutofill,
    this.autofillSaveHeader,
    this.embedded = false,
  });

  Widget _maybeSafeArea(Widget child) => embedded ? child : ColouredSafeArea(child: child);

  /// Closing the detail pane asks the same question as going back from the full-screen editor does
  Future<void> closeEmbedded(BuildContext context, EditEntryViewModel entry) async {
    // The wide layout's handler takes `close`, which keeps the pane from reopening the entry it was asked to close
    if (!entry.isDirty) {
      endEditing(false, close: true);
      return;
    }
    final str = S.of(context);
    final keep = await showDialog<bool>(
      routeSettings: RouteSettings(),
      context: context,
      builder: (context) => AlertDialog(
        title: Text(str.keep_your_changes_question),
        actions: <Widget>[
          OutlinedButton(child: Text(str.keep.toUpperCase()), onPressed: () => Navigator.of(context).pop(true)),
          OutlinedButton(child: Text(str.discard.toUpperCase()), onPressed: () => Navigator.of(context).pop(false)),
        ],
      ),
    );
    if (keep != null) endEditing(keep, close: true);
  }

  void changeIcon(BuildContext context, EntryColor? color) async {
    final cubit = BlocProvider.of<EntryCubit>(context);
    final iconPicked = await showDialog(
      barrierDismissible: true,
      context: context,
      builder: (BuildContext context) => IconChooser(
        customIcons: allCustomIcons,
        iconColor: Theme.of(context).brightness == Brightness.dark ? entryColorsContrast[color] : entryColors[color],
      ),
    );
    if (iconPicked != null) {
      cubit.changeIcon(iconPicked is KdbxIcon ? iconPicked : null, iconPicked is KdbxCustomIcon ? iconPicked : null);
    }
  }

  void changeColor(BuildContext context, EntryColor color) async {
    final cubit = BlocProvider.of<EntryCubit>(context);
    cubit.changeColor(color);
  }

  void changeExpiry(BuildContext context, DateTime? expiryTime) {
    final cubit = BlocProvider.of<EntryCubit>(context);
    cubit.changeExpiry(expiryTime);
  }

  /// Picks a file and attaches it. Returns the name the attachment was given, or null when nothing was attached.
  /// [isProtected] attaches it as a protected attachment (used for SSH key files).
  Future<KdbxKey?> _attachFile(BuildContext context, {bool isProtected = false}) async {
    final str = S.of(context);
    try {
      final result = await FilePicker.pickFile(type: FileType.any);
      final cleanupFuture = FilePicker.clearTemporaryFiles();

      final bytes = await result?.readAsBytes();
      if (bytes == null) {
        // User canceled the picker
        await cleanupFuture;
        return null;
      }
      final fileName = result?.name ?? UuidUtil.createNonCryptoUuid();
      KdbxKey? attached;
      if (context.mounted) {
        attached = await _attachFileContent(context, fileName, bytes, isProtected: isProtected);
      }
      await cleanupFuture;
      return attached;
    } on Exception catch (e) {
      l.e('${str.attachmentError} ${str.attachmentErrorDetails}');
      if (e is PlatformException) {
        if (e.code == 'read_external_storage_denied' && context.mounted) {
          alertUserToPermissionsProblem(context, 'attach');
          return null;
        }
      }
      if (context.mounted) {
        await DialogUtils.showErrorDialog(context, str.attachmentError, str.attachmentErrorDetails);
      } else {
        l.w('context was destroyed so could not notify user of previous error');
      }
      return null;
    }
  }

  Future<KdbxKey?> _attachFileContent(
    BuildContext context,
    String fileName,
    Uint8List bytes, {
    bool isProtected = false,
  }) async {
    final str = S.of(context);
    final cubit = BlocProvider.of<EntryCubit>(context);

    if (bytes.lengthInBytes > 250 * 1024) {
      await DialogUtils.showErrorDialog(context, str.vaultStatusError, str.entryAttachmentSizeError);
      return null;
    }

    if (bytes.lengthInBytes > 20 * 1024) {
      if (!await DialogUtils.showConfirmDialog(
        context: context,
        params: ConfirmDialogParams(content: str.entryAttachmentSizeWarning),
      )) {
        return null;
      }
    }

    return cubit.attachFile(fileName: fileName, bytes: bytes, isProtected: isProtected);
  }

  Future<void> _selectCustomKey(BuildContext context) async {
    final str = S.of(context);
    final cubit = BlocProvider.of<EntryCubit>(context);
    final key = await SimplePromptDialog(title: str.detNetField, labelText: str.fieldName).show(context);
    if (key != null && key.isNotEmpty) {
      if (isPasskeyStringName(key)) {
        if (!context.mounted) return;
        await DialogUtils.showSimpleAlertDialog(
          context,
          str.detNetField,
          str.fieldNameReserved,
          routeAppend: 'fieldNameReserved',
        );
        return;
      }
      final field = FieldViewModel.fromCustomAndBrowser(null, null, Field(name: key, value: ''));
      cubit.addField(field);
      //TODO:f focus keyboard on new field - maybe with an onNextAnimationFrame type of callback or maybe a bloclistener to inspect the old and new state
    }
  }

  Future<String?> _qrTextFromImageFile(BuildContext context) async {
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null) return null;
    // The picked file is not needed after it has been read
    final cleanupFuture = FilePicker.clearTemporaryFiles();
    try {
      if (!context.mounted) return null;
      return await _qrTextFromImageBytes(context, file.readAsBytes());
    } finally {
      await cleanupFuture;
    }
  }

  /// Returns the text of the QR code in the image, or tells the user that there is none and returns null.
  Future<String?> _qrTextFromImageBytes(BuildContext context, Future<Uint8List?> imageBytes) async {
    final bytes = await imageBytes;
    final text = bytes == null ? null : decodeQrFromImageBytes(bytes);
    if (text == null && context.mounted) {
      await DialogUtils.showSimpleAlertDialog(
        context,
        S.of(context).detOtpQrError,
        S.of(context).otpQrImageNotFound,
        routeAppend: 'totpQrImage',
      );
    }
    return text;
  }

  Future<OtpAuth?> _askForTotpSecret(BuildContext context) async {
    final str = S.of(context);
    Future<OtpAuth?> cleanOtpCodeCode(String totpCode) async {
      try {
        if (totpCode.startsWith(OtpAuth.URI_PREFIX)) {
          return OtpAuth.fromUri(Uri.parse(totpCode));
        }
        final cleaned = totpCode.replaceAll(' ', '');
        final value = base32.decode(cleaned);
        l.d('Got totp secret with ${value.lengthInBytes} bytes.');
        return OtpAuth(secret: value);
      } catch (e, stackTrace) {
        l.w('Invalid base32 code?', error: e, stackTrace: stackTrace);
        return null;
      }
    }

    if (PlatformCapabilities.current.supportsCameraScan) {
      final permission = await CameraScanner.ensurePermission(context);
      if (permission == null) {
        return null;
      }

      if (permission) {
        try {
          bool tryManualCodeEntryNext = false;
          while (!tryManualCodeEntryNext) {
            l.d('Opening barcode scanner.');

            final scan = await CameraScanner.scan();
            if (scan.status == CameraScanStatus.scanned) {
              final result = await cleanOtpCodeCode(scan.rawContent);
              if (!context.mounted) break;
              if (result == null) {
                final tryAgain = await DialogUtils.showConfirmDialog(
                  context: context,
                  params: ConfirmDialogParams(
                    title: str.detOtpQrWrong,
                    content: str.detOtpQrWrongBody,
                    positiveButtonText: str.tryAgain,
                    negativeButtonText: str.detSetupOtpManualButton,
                  ),
                );
                if (!tryAgain) {
                  tryManualCodeEntryNext = true;
                }
              } else {
                return result;
              }
            }
            if (scan.status == CameraScanStatus.error) {
              if (!context.mounted) break;
              final tryAgain = await DialogUtils.showConfirmDialog(
                context: context,
                params: ConfirmDialogParams(
                  title: str.detOtpQrError,
                  content: str.detOtpQrErrorBody,
                  positiveButtonText: str.tryAgain,
                  negativeButtonText: str.detSetupOtpManualButton,
                ),
              );
              if (!tryAgain) {
                tryManualCodeEntryNext = true;
              }
            }
            if (scan.status == CameraScanStatus.cancelled) {
              tryManualCodeEntryNext = true;
            }
          }
        } on CameraAccessDeniedException catch (e) {
          // We already tried to get the user to grant permission so if they really don't want to
          // by this point, they'll have to enter the code manually.
          l.i('User denied camera permission.. Automatically continuing to manual code entry.', error: e);
        } on PlatformException catch (e, stackTrace) {
          l.e(
            'Unknown PlatformException. Automatically continuing to manual code entry.',
            error: e,
            stackTrace: stackTrace,
          );
        } catch (e, stackTrace) {
          l.w(
            'Error during barcode scanning. Automatically continuing to manual code entry.',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }
    }

    while (true) {
      if (!context.mounted) return null;
      final totpCode = await SimplePromptDialog(
        title: str.otpManualTitle,
        bodyText: PlatformCapabilities.current.supportsCameraScan ? str.otpExplainer1 : str.otpPasteExplainer,
        labelText: str.otpCodeLabel,
        icon: Icon(Icons.lock_clock),
        extraActions: [
          PromptAction(
            label: str.otpImportQrFromImage,
            icon: Icons.image_search,
            run: () => _qrTextFromImageFile(context),
          ),
          if (canReadClipboardImage)
            PromptAction(
              label: str.otpPasteQrFromClipboard,
              icon: Icons.content_paste,
              run: () => _qrTextFromImageBytes(context, readClipboardImage()),
            ),
        ],
      ).show(context);
      if (totpCode == null) {
        return null;
      }
      final result = await cleanOtpCodeCode(totpCode);
      if (!context.mounted) return null;
      if (result == null) {
        await DialogUtils.showSimpleAlertDialog(
          context,
          str.otpManualError,
          str.otpManualErrorBody,
          routeAppend: 'totpInvalidKey',
        );
      } else {
        return result;
      }
    }
  }

  /// When the entry is loaded again from the vault the editor starts again, so its fields show the new values (see
  /// [EntryLoaded.generation])
  @override
  Widget build(BuildContext context) => BlocSelector<EntryCubit, EntryState, int>(
    selector: (state) => state is EntryLoaded ? state.generation : -1,
    builder: (context, generation) => KeyedSubtree(
      key: ValueKey(generation),
      child: Builder(builder: _buildEditor),
    ),
  );

  Widget _buildEditor(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return BlocBuilder<EntryCubit, EntryState>(
      builder: (context, state) {
        if (state is! EntryLoaded) return Container();
        final EditEntryViewModel entry = state.entry;
        return BlocBuilder<VaultCubit, VaultState>(
          builder: (context, state) {
            final loadedState = state;
            if (loadedState is VaultLoaded) {
              return _maybeSafeArea(
                Scaffold(
                  key: key,
                  appBar: savingViaAutofill
                      ? AppBar(
                          backgroundColor: theme.scaffoldBackgroundColor,
                          title: Image(image: AssetImage('assets/vault.png'), excludeFromSemantics: true, height: 32),
                          centerTitle: true,
                          toolbarHeight: 48,
                          leading: IconButton(
                            iconSize: 24,
                            icon: Icon(Icons.arrow_back),
                            // Goes through the PopScope below so the user is asked whether to save
                            onPressed: () async => await Navigator.of(context).maybePop(),
                          ),
                        )
                      : _PaneWidthAppBar(
                          builder: (context, narrow) => AppBar(
                            automaticallyImplyLeading: !embedded,
                            leading: embedded
                                ? IconButton(
                                    icon: const Icon(Icons.close),
                                    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                                    // Same keep or discard question as the route's back button asks
                                    onPressed: () async => await closeEmbedded(context, entry),
                                  )
                                : null,
                            actions: [
                              if (embedded && entry.isDirty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                                  // The detail pane can be too narrow for the labelled button next to the other actions
                                  child: narrow
                                      ? IconButton.filled(
                                          icon: const Icon(Icons.check_circle),
                                          tooltip: str.saveChanges,
                                          onPressed: () => endEditing(true),
                                        )
                                      : FilledButton.icon(
                                          icon: Icon(Icons.check_circle),
                                          label: Text(str.saveChanges.toUpperCase()),
                                          onPressed: () => endEditing(true),
                                        ),
                                ),
                              Visibility(
                                visible: onDelete != null,
                                child: IconButton(
                                  icon: Icon(Icons.delete),
                                  onPressed: () {
                                    onDelete!();
                                  },
                                ),
                              ),
                              OpenContainer<bool>(
                                key: ValueKey('history view icon container'),
                                tappable: false,
                                closedShape: RoundedRectangleBorder(),
                                closedElevation: 0,
                                closedColor: Colors.transparent,
                                transitionType: ContainerTransitionType.fade,
                                transitionDuration: const Duration(milliseconds: 300),
                                openBuilder: (context, close) {
                                  return EntryHistoryWidget(
                                    key: ValueKey('history view'),
                                    revertTo: revertTo,
                                    deleteAt: deleteAt,
                                  );
                                },
                                closedBuilder: (context, open) {
                                  return Visibility(
                                    visible: entry.history.isNotEmpty,
                                    child: IconButton(
                                      icon: Icon(Icons.history),
                                      onPressed: () {
                                        open();
                                      },
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                  body: PopScope(
                    canPop: !savingViaAutofill && !entry.isDirty,
                    onPopInvokedWithResult: (bool didPop, Object? result) async {
                      if (didPop) {
                        return;
                      }
                      final result = await showDialog(
                        routeSettings: RouteSettings(),
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(
                            savingViaAutofill ? str.autofillSaveEntryQuestion : str.keep_your_changes_question,
                          ),
                          actions: <Widget>[
                            OutlinedButton(
                              child: Text((savingViaAutofill ? str.save : str.keep).toUpperCase()),
                              onPressed: () => Navigator.of(context).pop(true),
                            ),
                            OutlinedButton(
                              child: Text(str.discard.toUpperCase()),
                              onPressed: () => Navigator.of(context).pop(false),
                            ),
                          ],
                        ),
                      );
                      if (result != null) {
                        endEditing(result);
                      }
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16.0),
                              child: SafeArea(
                                top: false,
                                left: false,
                                child: Column(
                                  children: <Widget>[
                                    //TODO:f: mention that Android failed to supply accurate password data if isCompatMode true
                                    !savingViaAutofill
                                        ? const SizedBox(height: 8)
                                        : Padding(
                                            padding: const EdgeInsets.fromLTRB(16.0, 12, 16, 24),
                                            child: autofillSaveHeader ?? const SizedBox.shrink(),
                                          ),
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: <Widget>[
                                        const SizedBox(width: 16),
                                        GestureDetector(
                                          onTap: () {
                                            changeIcon(context, entry.color);
                                          },
                                          child: entry.getIcon(48, Theme.of(context).brightness == Brightness.dark),
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: entry.fields
                                              .take(1)
                                              .map(
                                                (f) => EntryField(
                                                  fieldType: FieldType.string,
                                                  key: ValueKey(f.fieldKey ?? 'first field of a corrupt entry'),
                                                  entry: entry,
                                                  field: f,
                                                  onDelete: () => {},
                                                  onChangeIcon: () => changeIcon(context, entry.color),
                                                ),
                                              )
                                              .first,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    ...entry.fields
                                        .skip(1)
                                        .map((f) {
                                          final key = f.fieldKey;
                                          if (key == null) {
                                            l.e(
                                              'field key is unknown. Failed field configuration: ${f.browserModel?.toJson()}',
                                            );
                                            return Text(str.openError + str.errorCorruptField);
                                          }
                                          return EntryField(
                                            fieldType: f.isTotp
                                                ? FieldType.otp
                                                : f.isCheckbox
                                                ? FieldType.checkbox
                                                : FieldType.string,
                                            key: ValueKey(key),
                                            entry: entry,
                                            field: f,
                                            onDelete: () {
                                              final cubit = BlocProvider.of<EntryCubit>(context);
                                              cubit.removeField(f);
                                            },
                                            onChangeIcon: () => {},
                                          );
                                        })
                                        .expand((el) => [el, const SizedBox(height: 8)]),
                                    ...entry.binaryMapEntries.isEmpty
                                        ? []
                                        : entry.binaryMapEntries.map((e) {
                                            return BinaryCardWidget(
                                              key: ValueKey('${e.key.key}-${e.value.valueHashCode}'),
                                              entry: entry,
                                              attachment: e,
                                              readOnly: false,
                                            );
                                          }),
                                    Divider(indent: 16, endIndent: 16),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
                                          child: Text(str.detGroup),
                                        ),
                                        Expanded(
                                          child: Tooltip(
                                            message: entry.groupNames.join(' » '),
                                            child: Text(entry.groupNames.last),
                                          ),
                                        ),
                                        OpenContainer<bool>(
                                          key: ValueKey('move entry to new group screen'),
                                          tappable: false,
                                          closedShape: RoundedRectangleBorder(),
                                          closedElevation: 0,
                                          closedColor: Colors.transparent,
                                          transitionType: ContainerTransitionType.fade,
                                          transitionDuration: const Duration(milliseconds: 300),
                                          openBuilder: (context, close) {
                                            return EntryMoveTreeWidget(title: str.chooseNewParentGroupForEntry);
                                          },
                                          closedBuilder: (context, open) {
                                            return Padding(
                                              padding: const EdgeInsets.only(left: 12.0, right: 16.0),
                                              child: OutlinedButton.icon(
                                                label: Text(str.move),
                                                icon: const Icon(Icons.drive_file_move),
                                                onPressed: () => open(),
                                              ),
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                    LabelsWidget(
                                      tags: entry.tags,
                                      otherKnownTags: loadedState.vault.files.current.trimmedTags
                                          .map((t) => Tag(t, true))
                                          .where((t) => !entry.tags.any((et) => et.lowercase == t.lowercase))
                                          .toList(),
                                    ),
                                    Row(
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
                                          child: Text(str.color),
                                        ),
                                        Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.fromLTRB(0.0, 16.0, 0.0, 16.0),
                                            child: ColorChooser(
                                              currentColor: entry.color,
                                              onChangeColor: (EntryColor color) => changeColor(context, color),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Divider(indent: 16, endIndent: 16),
                                    if (entry.passkey != null) ...[
                                      EntryPasskeySection(passkey: entry.passkey!),
                                      Divider(indent: 16, endIndent: 16),
                                    ],
                                    IntegrationSettingsWidget(),
                                    Divider(indent: 16, endIndent: 16),
                                    EntrySshSectionWidget(),
                                    Divider(indent: 16, endIndent: 16),
                                    Row(
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
                                          child: Text(str.detCreated),
                                        ),
                                        Tooltip(
                                          message:
                                              '${Jiffy.parseFromDateTime(entry.createdTime.toLocal()).yMMMMEEEEd} ${Jiffy.parseFromDateTime(entry.createdTime.toLocal()).jms}',
                                          child: Text(Jiffy.parseFromDateTime(entry.createdTime).fromNow()),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
                                          child: Text(str.detUpdated),
                                        ),
                                        Tooltip(
                                          message:
                                              '${Jiffy.parseFromDateTime(entry.modifiedTime.toLocal()).yMMMMEEEEd} ${Jiffy.parseFromDateTime(entry.modifiedTime.toLocal()).jms}',
                                          child: Text(Jiffy.parseFromDateTime(entry.modifiedTime).fromNow()),
                                        ),
                                      ],
                                    ),
                                    EntryExpiryRow(
                                      expires: entry.expires,
                                      expiryTime: entry.expiryTime,
                                      onChanged: (expiry) => changeExpiry(context, expiry),
                                    ),
                                    // A new entry is not in the vault yet, so has nothing to show
                                    if (entry.uuid != null)
                                      EntryDeveloperInfo(
                                        uuid: entry.uuid!,
                                        findEntry: () =>
                                            BlocProvider.of<VaultCubit>(context).findEntryByUuid(entry.uuid!.uuid),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Visibility(
                          visible: (savingViaAutofill || entry.isDirty) && MediaQuery.of(context).viewInsets.bottom > 0,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 8.0, top: 4),
                            child: FilledButton.icon(
                              style: aboveKeyboardButtonStyle(withIcon: true),
                              icon: Icon(Icons.check_circle),
                              label: Text(
                                (savingViaAutofill ? str.save : str.saveChanges).toUpperCase(),
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onPressed: () => endEditing(true),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  extendBody: true,
                  floatingActionButton: SpeedDial(
                    children: [
                      SpeedDialChild(
                        label: str.addField,
                        child: Icon(Icons.label),
                        onTap: () async => await _selectCustomKey(context),
                      ),
                      if (!entry.fields.any((f) => f.isTotp))
                        SpeedDialChild(
                          label: str.addTOTPSecret,
                          child: Icon(Icons.lock_clock),
                          onTap: () async {
                            final cubit = BlocProvider.of<EntryCubit>(context);
                            final totp = await _askForTotpSecret(context);
                            if (totp != null) {
                              final field = FieldViewModel.fromCustomAndBrowser(
                                KdbxKeyCommon.OTP,
                                ProtectedValue.fromString(totp.toUri().toString()),
                                null,
                              );
                              cubit.addField(field);
                            }
                          },
                        ),
                      SpeedDialChild(
                        label: str.addAttachment,
                        child: Icon(Icons.attach_file),
                        onTap: () async {
                          await _attachFile(context);
                        },
                      ),
                    ],
                    icon: Icons.add,
                    activeIcon: Icons.close,
                    useRotationAnimation: true,
                    childPadding: const EdgeInsets.all(5),
                    spaceBetweenChildren: 4,
                    spacing: 3,
                    overlayColor: Colors.black,
                  ),
                  floatingActionButtonLocation: embedded
                      ? FloatingActionButtonLocation.endFloat
                      : FloatingActionButtonLocation.endDocked,
                  bottomNavigationBar: embedded
                      ? null
                      : BottomBarWidget(
                          () {
                            unawaited(
                              showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.only(
                                    topLeft: Radius.circular(10.0),
                                    topRight: Radius.circular(10.0),
                                  ),
                                ),
                                builder: (BuildContext context) {
                                  return BottomDrawerWidget();
                                },
                              ),
                            );
                          },
                          centreButton: Visibility(
                            visible:
                                (entry.isDirty || savingViaAutofill) && MediaQuery.of(context).viewInsets.bottom <= 0,
                            child: FilledButton.icon(
                              style: bottomBarButtonStyle(context, withIcon: true),
                              icon: Icon(Icons.check_circle),
                              label: Text(
                                (savingViaAutofill ? str.save : str.saveChanges).toUpperCase(),
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onPressed: () => endEditing(true),
                            ),
                          ),
                        ),
                ),
              );
            }
            return ColouredSafeArea(
              child: Scaffold(
                key: key,
                appBar: AppBar(title: Text(str.openError)),
                body: Center(child: Text('Entry not found. Please close and re-launch the app.')),
              ),
            );
          },
        );
      },
    );
  }
}

class StringEntryFieldEditor extends StatelessWidget {
  const StringEntryFieldEditor({
    super.key,
    required this.onChange,
    required this.controller,
    required this.formFieldKey,
    required this.focusNode,
    this.fieldKey,
    required this.delegate,
    required this.field,
    this.tapRegionGroupId,
  });

  final Key formFieldKey;
  final FocusNode focusNode;
  final KdbxKey? fieldKey;
  final TextEditingController controller;
  final Object? tapRegionGroupId;
  final FormFieldSetter<String> onChange;
  final FieldDelegate delegate;
  final FieldViewModel field;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        TextFormField(
          key: formFieldKey,
          maxLines: field.keyboardType == TextInputType.multiline ? 7 : 3,
          minLines: 1,
          focusNode: focusNode,
          groupId: tapRegionGroupId ?? EditableText,
          decoration: InputDecoration(
            border: OutlineInputBorder(),
            labelText: field.name ?? fieldKey?.key,
            prefixIcon: field.icon != null ? Icon(field.icon) : null,
          ),
          keyboardType: field.keyboardType,
          autocorrect: field.autocorrect,
          enableSuggestions: field.enableSuggestions,
          textCapitalization: field.textCapitalization,
          controller: controller,
          onChanged: (value) {
            IdleActivity.record();
            onChange(value);
          },
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, child) {
            if (fieldKey == KdbxKeyCommon.PASSWORD || field.protect) {
              return OpenContainer<bool>(
                key: ValueKey('generate single password screen'),
                tappable: false,
                closedShape: RoundedRectangleBorder(),
                closedElevation: 0,
                closedColor: Colors.transparent,
                transitionType: ContainerTransitionType.fade,
                transitionDuration: const Duration(milliseconds: 300),
                openBuilder: (context, close) {
                  return PasswordGeneratorWidget(
                    key: ValueKey('password generator'),
                    apply: (String password) {
                      controller.text = password;
                      onChange(password);
                    },
                  );
                },
                closedBuilder: (context, open) {
                  return IconButton(
                    tooltip: str.footerTitleGen,
                    icon: const Icon(Icons.flash_on),
                    onPressed: () => open(),
                  );
                },
              );
            }
            return const SizedBox();
          },
        ),
      ],
    );
  }
}

abstract class FieldDelegate {
  Future<void> openUrl();
}

enum FieldType { string, otp, checkbox }

class ObscuredEntryFieldEditor extends StatelessWidget {
  const ObscuredEntryFieldEditor({super.key, required this.onPressed, required this.field});

  final VoidCallback onPressed;
  final FieldViewModel field;

  @override
  Widget build(BuildContext context) {
    const color = Colors.black87;
    final theme = Theme.of(context);
    final str = S.of(context);

    return Stack(
      alignment: Alignment.centerRight,
      children: [
        InputDecorator(
          decoration: InputDecoration(
            border: OutlineInputBorder(),
            labelText: field.name ?? field.key?.key,
            prefixIcon: field.icon != null ? Icon(field.icon) : null,
          ),
          child: Text('*anythIng*', style: TextStyle(color: color.withValues(alpha: 0), fontSize: 16)),
        ),
        Positioned.fill(
          top: 12,
          bottom: 12,
          left: 8,
          right: 8,
          child: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
              child: TextButton(
                onPressed: onPressed,
                child: Container(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.only(left: 32.0, right: 24.0),
                  child: Text(
                    str.protectedClickToReveal,
                    style: TextStyle(color: theme.brightness == Brightness.dark ? Colors.white : theme.primaryColor),
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.visibility),
          // color: theme.brightness == Brightness.dark ? Colors.white : theme.primaryColor,
          tooltip: str.showProtectedField,
          onPressed: onPressed,
        ),
      ],
    );
  }
}

enum EntryAction { changeIcon, copy, copyRawData, rename, protect, delete, openInBrowser }

/// The app bar of the entry detail pane that knows how much width the pane has (the app bar fills it), so that its actions
/// can drop their labels instead of overflowing when the wide layout leaves little room for the pane.
class _PaneWidthAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _PaneWidthAppBar({required this.builder});

  /// Room for the close button, a labelled "Confirm changes" button, delete and history, in the longer translations too
  static const double narrowerThan = 480;

  final Widget Function(BuildContext context, bool narrow) builder;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) => builder(context, constraints.maxWidth < narrowerThan));
  }
}
