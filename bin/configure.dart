/// `dart run just_cloud_services_flutter_sdk:configure`: writes
/// `lib/just_cloud_options.dart` from the project's
/// `just_cloud_services.json`, and its other environments' configs
/// (`just_cloud_services.dev.json`, say). Run it with `--help` for its
/// options.
library;

import 'dart:io';

import 'package:just_cloud_services_flutter_sdk/src/configure.dart';

void main(List<String> args) {
  exitCode = configure(args);
}
