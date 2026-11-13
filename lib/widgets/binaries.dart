import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/model/entry.dart';
import 'package:mime/mime.dart';

import '../files/attachment_opener.dart';
import '../files/file_exporter.dart';
import '../generated/l10n.dart';
import '../permissions.dart';
import 'dialog_utils.dart';

abstract class AttachmentSource {
  Future<Uint8List> readAttachmentBytes(KdbxBinary binary);
  Future<void> attachFile({required KdbxEntry entry, required String fileName, required Uint8List bytes});
}

class AttachmentSourceKdbx extends AttachmentSource {
  @override
  Future<Uint8List> readAttachmentBytes(KdbxBinary binary) async {
    return binary.value;
  }

  @override
  Future<void> attachFile({required KdbxEntry entry, required String fileName, required Uint8List bytes}) async {
    entry.createBinary(isProtected: false, name: fileName, bytes: bytes);
  }
}

//TODO:f: Create file storage service and communicate with it from here
// class AttachmentSourceKeeVaultAccount extends AttachmentSource {
//   @override
//   Future<void> attachFile({
//     required KdbxEntry entry,
//     required String fileName,
//     required Uint8List bytes,
//   }) async {
//     final attached = await attachFileToAccount(
//       entry: entry,
//       fileName: fileName,
//       bytes: bytes,
//     );
//     if (attached) {
//       return;
//     }
//     entry.createBinary(
//       isProtected: false,
//       name: fileName,
//       bytes: bytes,
//     );
//   }

// Future<bool> attachFileToAccount({
//   required KdbxEntry entry,
//   required String fileName,
//   required Uint8List bytes,
// }) async {
//   try {
//     final attachmentInfo = await kvAccount.createAttachment(name: fileName, bytes: bytes);
//     final attachmentInfo =
//         KeeVaultAccountAttachmentMetadata(format: AttachmentFormat.gzipChaCha7539, id: "", secret: "", size: 0);
//     final info = "";
//     //[attachmentInfo.identifier, json.encode(attachmentInfo.toJson())].join();
//     entry.createBinary(
//       isProtected: false,
//       name: fileName,
//       bytes: utf8.encode(info) as Uint8List,
//     );
//     return true;
//   } catch (e, stack) {
//     l.e('Error while uploading attachment.', e, stack);
//     rethrow;
//   }
// }

//   @override
//   Future<Uint8List> readAttachmentBytes(KdbxBinary binary) async {
//     throw Exception("Not implemented");
//     //TODO:f: check in local cache first and then communicate with file storage service over the network
//   }
// }

class KeeVaultAccountAttachmentMetadata {
  KeeVaultAccountAttachmentMetadata({required this.id, required this.secret, required this.format, required this.size});

  final String id;
  final String secret;
  // enum
  final AttachmentFormat format;
  final int size;

  String get identifier => prefixIdentifier;

  //TODO:f: finalise prefix identifier choice
  static const prefixIdentifier = 'https://s.kee.pm/a ';

  static final prefixIdentifierBytes = utf8.encode(prefixIdentifier);

  Map<String, dynamic> toMap() {
    return {'id': id, 'secret': secret, 'format': format.index, 'size': size};
  }

  factory KeeVaultAccountAttachmentMetadata.fromMap(Map<String, dynamic> map) {
    return KeeVaultAccountAttachmentMetadata(
      id: map['id'] ?? '',
      secret: map['secret'] ?? '',
      format: AttachmentFormat.values[map['format'] ?? 0],
      size: map['size']?.toInt() ?? 0,
    );
  }

  String toJson() => json.encode(toMap());

  factory KeeVaultAccountAttachmentMetadata.fromJson(String source) =>
      KeeVaultAccountAttachmentMetadata.fromMap(json.decode(source));

  @override
  String toString() {
    return 'KeeVaultAccountAttachmentMetadata(id: $id, secret: $secret, format: $format, size: $size)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is KeeVaultAccountAttachmentMetadata &&
        other.id == id &&
        other.secret == secret &&
        other.format == format &&
        other.size == size;
  }

  @override
  int get hashCode {
    return id.hashCode ^ secret.hashCode ^ format.hashCode ^ size.hashCode;
  }
}

enum AttachmentFormat { gzipChaCha7539, unsupported }

class BinaryCardWidget extends StatelessWidget {
  const BinaryCardWidget({super.key, required this.entry, required this.attachment, required this.readOnly});

  final EntryViewModel entry;
  final MapEntry<KdbxKey, KdbxBinary> attachment;
  final bool readOnly;

  void _deleteFile(BuildContext context, KdbxKey key) {
    final cubit = BlocProvider.of<EntryCubit>(context);
    cubit.removeFile(key: key);
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: theme.brightness == Brightness.dark ? Colors.white60 : Color(0xffbababa), width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: EdgeInsets.symmetric(horizontal: 12),
            leading: Icon(Icons.attach_file),
            minLeadingWidth: 24,
            title: Text(attachment.key.key),
            subtitle: Text(str.sizeBytes(attachment.value.value.length), style: theme.textTheme.bodySmall),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (AttachmentOpener.instance.usesShareSheet)
                  Builder(
                    builder: (BuildContext context) {
                      return TextButton.icon(
                        onPressed: () async {
                          final box = context.findRenderObject() as RenderBox?;
                          WidgetsBinding.instance.addPostFrameCallback((_) async {
                            final attachmentSource = AttachmentSourceKdbx();
                            final bytes = await attachmentSource.readAttachmentBytes(attachment.value);
                            final mimeType = lookupMimeType(
                              attachment.key.key,
                              headerBytes: bytes.length > defaultMagicNumbersMaxLength
                                  ? Uint8List.sublistView(bytes, 0, defaultMagicNumbersMaxLength)
                                  : null,
                            );
                            l.d('Sharing attachment with mimeType $mimeType');
                            await AttachmentOpener.instance.share(
                              fileName: attachment.key.key,
                              bytes: bytes,
                              mimeType: mimeType,
                              subject: 'Kee Vault attachment',
                              origin: box!.localToGlobal(Offset.zero) & box.size,
                            );
                          });
                        },
                        icon: Icon(Icons.share),
                        label: Text(str.share.toUpperCase()),
                      );
                    },
                  ),
                // TextButton.icon(
                //   onPressed: () async {
                //     final attachmentSource = AttachmentSourceKdbx();
                //     final bytes = await attachmentSource.readAttachmentBytes(attachment.value);
                //     l.d('Opening attachment');

                //     final tempDir = await getTemporaryDirectory();
                //     final file = File('${tempDir.path}/{attachment.key.key}');
                //     await file.create(recursive: true);
                //     await file.writeAsBytes(bytes, flush: true);
                //     try {
                //       final result = await OpenFile.open(file.path,);
                //       if (result.type == ResultType.noAppToOpen) {
                //         //TODO:f: ...
                //       }
                //     } finally {
                //       await file.delete();
                //     }
                //   },
                //   icon: Icon(Icons.open_in_new),
                //   label: Text(str.openOpen.toUpperCase()),
                // ),
                PopupMenuButton(
                  icon: const Icon(Icons.more_vert),
                  offset: const Offset(0, 32),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      onTap: () async {
                        WidgetsBinding.instance.addPostFrameCallback((_) async {
                          final sm = ScaffoldMessenger.of(context);
                          try {
                            final attachmentSource = AttachmentSourceKdbx();
                            final bytes = await attachmentSource.readAttachmentBytes(attachment.value);
                            l.d('Exporting attachment');
                            final outputFilename = await FileExporter.instance.saveFile(
                              fileName: attachment.key.key,
                              data: bytes,
                              mimeType: lookupMimeType(attachment.key.key) ?? 'application/octet-stream',
                            );
                            if (outputFilename == null) {
                              l.d('File system integration reports that the export was cancelled.');
                              return;
                            }
                            l.i('Exported attachment to $outputFilename');
                            sm.showSnackBar(
                              SnackBar(
                                content: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(FileExporter.instance.isDownload ? str.downloadStarted : str.exported),
                                  ],
                                ),
                                duration: Duration(seconds: 3),
                              ),
                            );
                          } on Exception catch (e, st) {
                            l.e('Export failed', error: e, stackTrace: st);
                            if (e is PlatformException) {
                              if (e.code == 'read_external_storage_denied' && context.mounted) {
                                alertUserToPermissionsProblem(context, 'export');
                                return;
                              }
                            }
                            if (context.mounted) {
                              await DialogUtils.showErrorDialog(context, str.exportError, str.exportErrorDetails);
                            } else {
                              l.w('context was destroyed so could not notify user of previous error');
                            }
                          }
                        });
                      },
                      child: ListTile(leading: const Icon(Icons.download), title: Text(str.export)),
                    ),
                    if (AttachmentOpener.instance.canOpenWithDefaultApp)
                      PopupMenuItem(
                        onTap: () async {
                          WidgetsBinding.instance.addPostFrameCallback((_) async {
                            final attachmentSource = AttachmentSourceKdbx();
                            final bytes = await attachmentSource.readAttachmentBytes(attachment.value);
                            final opened = await AttachmentOpener.instance.openWithDefaultApp(
                              fileName: attachment.key.key,
                              bytes: bytes,
                            );
                            if (!opened && context.mounted) {
                              await DialogUtils.showErrorDialog(context, str.exportError, str.openWithDefaultAppError);
                            }
                          });
                        },
                        child: ListTile(leading: const Icon(Icons.open_in_new), title: Text(str.openWithDefaultApp)),
                      ),
                    if (!readOnly)
                      PopupMenuItem(
                        onTap: () async {
                          WidgetsBinding.instance.addPostFrameCallback((_) async {
                            final proceed = await DialogUtils.showConfirmDialog(
                              context: context,
                              params: ConfirmDialogParams(content: str.attachmentConfirmDelete(attachment.key.key)),
                            );
                            if (proceed && context.mounted) {
                              _deleteFile(context, attachment.key);
                            }
                          });
                        },
                        child: ListTile(leading: const Icon(Icons.delete), title: Text(str.delete)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
