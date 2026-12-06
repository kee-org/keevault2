// Used where dart:io is not available (the web). There are no Unix sockets there.
import 'package:keevault/ssh_agent/agent/connection_context.dart';

SshPeerInfo readUnixPeerInfo(Object socket, {required int ownUid}) => SshPeerInfo.unknown;

bool Function()? unixPeerStillValidHook(Object socket, SshPeerInfo captured, {required int ownUid}) => null;
