// Signs the player in to Just Cloud Services, sends a score and reads the
// board's top ten.
//
// In a game, run `dart run just_cloud_services_flutter_sdk:configure` first:
// it writes lib/just_cloud_options.dart from the project's config file, and
// `JustCloud.initialize(DefaultJustCloudOptions.currentPlatform)` then gives
// every class its game and addresses. Here they come from the
// `--dart-define`s instead:
//
//   flutter run --dart-define=JUST_CLOUD_PLAYERS_API=https://… \
//     --dart-define=JUST_CLOUD_DATA_API=https://… \
//     --dart-define=JUST_CLOUD_API_KEY=jcs_…
import 'package:flutter/widgets.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_services/just_game_services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final players = JustCloudAuthProvider(game: 'dustline');
  final boards = JustCloudLeaderboardProvider(players);
  final engine = Engine(
    config: EngineConfig(services: [AuthManager()..registerProvider(players)]),
  );
  await engine.initialize();

  // The player kept on this device, or a new anonymous one.
  final user = await engine.auth.signIn();
  debugPrint('Signed in as ${user?.uid}');

  try {
    await boards.submit('high-scores', 1200);
    final top = await boards.top('high-scores');
    for (final row in top.scores) {
      debugPrint('${row.rank}. ${row.name}: ${row.score}');
    }
  } on DataException catch (error) {
    // Words a game can show its player.
    debugPrint(error.message);
  }
}
