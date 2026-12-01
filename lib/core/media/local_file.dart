/// Photos just picked or taken live in a different place on each platform: a file on a device,
/// a temporary browser address on the web.
library;

export 'local_file_io.dart' if (dart.library.js_interop) 'local_file_web.dart';
