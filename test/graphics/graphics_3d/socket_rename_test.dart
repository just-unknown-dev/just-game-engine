// The 3-D socket was renamed Socket3DComponent in 2.1 (the twin of
// Socket2DComponent): a scene saved with the old name still loads, its
// socket on its bone, and saves under the new one.
@Tags(['graphics3d'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

void main() {
  test('a scene saved with SocketComponent loads a Socket3DComponent', () {
    final world = World(extensions: [BuiltInComponents.extension])
      ..initialize();
    addTearDown(world.dispose);
    Graphics3D.registerDefinitions(world.context);
    SceneLoader.load(world, {
      'version': SceneFormat.current,
      'entities': [
        {
          'name': 'Sword',
          'components': [
            {
              'type': 'SocketComponent',
              'fields': {'node': 'hand.R'},
            },
          ],
        },
      ],
    });
    final sword = world.findEntityByName('Sword')!;
    expect(sword.getComponent<Socket3DComponent>()?.node, 'hand.R');
    expect(
      world.context.definitions.encode(
        sword.getComponent<Socket3DComponent>()!,
      )!['type'],
      'Socket3DComponent',
    );
    expect(BuiltInComponents.renamed, {'SocketComponent': 'Socket3DComponent'});
  });
}
