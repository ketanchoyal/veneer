import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veneer/src/core/native_menu.dart' show encodeMenu;
import 'package:veneer/veneer.dart';

void main() {
  test('submenus and sections encode their children, and a pick is '
      'reported by its depth-first place', () {
    final picked = <String>[];
    final menu = [
      NativeMenuItem(title: 'Nutrition', onSelected: () => picked.add('n')),
      NativeMenuItem.submenu(
        title: 'Share',
        children: [
          NativeMenuItem(title: 'Copy link', onSelected: () => picked.add('c')),
          NativeMenuItem(title: 'Message', onSelected: () => picked.add('m')),
        ],
      ),
      const NativeMenuItem.divider(),
      NativeMenuItem.section(
        title: 'Problems',
        children: [
          NativeMenuItem(
            title: 'Report',
            destructive: true,
            onSelected: () => picked.add('r'),
          ),
        ],
      ),
    ];
    final encoded = menu.map((item) => item.encode()).toList();
    expect((encoded[1]['children']! as List).length, 2);
    expect(encoded[3]['section'], isTrue);
    expect(encoded[3]['title'], 'Problems');

    // Nutrition 0, Share 1, Copy link 2, Message 3, divider 4,
    // Problems 5, Report 6: as the native side numbers them.
    for (final i in [0, 2, 3, 6]) {
      NativeMenuItem.at(menu, i)?.onSelected?.call();
    }
    expect(picked, ['n', 'c', 'm', 'r']);
    expect(NativeMenuItem.at(menu, 99), isNull);

    final handlers = <String, VoidCallback?>{};
    encodeMenu('7', menu, handlers);
    handlers['7.menu3']!();
    expect(picked.last, 'm');
  });

  test('a menu without submenus keeps each item at its index', () {
    final menu = [
      const NativeMenuItem(title: 'A'),
      const NativeMenuItem.divider(),
      const NativeMenuItem(title: 'B'),
    ];
    expect(NativeMenuItem.at(menu, 2)!.title, 'B');
  });
}
