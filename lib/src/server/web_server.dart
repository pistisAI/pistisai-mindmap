// The desktop app can serve its own web build on the local network. Off by
// default; started from the Share dialog. The web build has no socket, so this
// file resolves to a stub there.
export 'web_server_stub.dart' if (dart.library.io) 'web_server_io.dart';
