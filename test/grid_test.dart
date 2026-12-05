import 'package:flutter_test/flutter_test.dart';
import 'package:picotabs/board.dart';
import 'package:picotabs/grid.dart';

Tile tile(String id, {int row = -1, int col = -1, int colSpan = 1, int rowSpan = 1}) =>
    Tile.app(id, row: row, col: col, colSpan: colSpan, rowSpan: rowSpan);

const grid = GridPlacement(crossAxisCount: 4);

List<GridItem> items(List<Tile> tiles) => tiles.cast<GridItem>();

void main() {
  group('first fit', () {
    test('fills left to right, then down', () {
      final tiles = [for (var i = 0; i < 5; i++) tile('a$i')];
      grid.assignMissingPositions(items(tiles));

      expect(tiles.map((t) => (t.row, t.col)),
          [(0, 0), (0, 1), (0, 2), (0, 3), (1, 0)]);
    });

    test('leaves a placed tile exactly where it is', () {
      // An app arriving because it was installed must not rearrange a page
      // somebody built.
      final anchored = tile('anchored', row: 5, col: 2);
      final arriving = tile('arriving');

      grid.assignMissingPositions(items([anchored, arriving]));

      expect((anchored.row, anchored.col), (5, 2));
      expect((arriving.row, arriving.col), (0, 0));
    });

    test('goes round a wide tile rather than under it', () {
      final wide = tile('wide', row: 0, col: 0, colSpan: 4);
      final next = tile('next');

      grid.assignMissingPositions(items([wide, next]));

      expect((next.row, next.col), (1, 0));
    });

    test('fits a tall tile only where it has the height', () {
      final tall = tile('tall', rowSpan: 2);
      final blocker = tile('blocker', row: 1, col: 0);

      grid.assignMissingPositions(items([blocker, tall]));

      expect((tall.row, tall.col), (0, 1));
    });

    test('places nothing twice', () {
      final tiles = [for (var i = 0; i < 12; i++) tile('a$i')];
      grid.assignMissingPositions(items(tiles));

      final cells = <Cell>{};
      for (final t in tiles) {
        for (final cell in grid.cellsFor(t.row, t.col, t.colSpan, t.rowSpan)) {
          expect(cells.add(cell), isTrue, reason: 'two tiles on $cell');
        }
      }
    });
  });

  group('moving', () {
    test('a clear step just moves', () {
      final one = tile('one', row: 0, col: 0);
      grid.moveByDelta(items([one]), one, 0, 1);
      expect((one.row, one.col), (0, 1));
    });

    test('jumps clean past whatever is in the way', () {
      // Not a swap and not a nudge: a tile boxed in on one side should not
      // need everything around it relocated first just to get past.
      final mover = tile('mover', row: 0, col: 0);
      final wall = [tile('w1', row: 0, col: 1), tile('w2', row: 0, col: 2)];

      grid.moveByDelta(items([mover, ...wall]), mover, 0, 1);

      expect((mover.row, mover.col), (0, 3));
    });

    test('refuses when the scan runs off the side', () {
      final stuck = tile('stuck', row: 0, col: 3);
      final moved = grid.moveByDelta(items([stuck]), stuck, 0, 1);

      expect(moved, isEmpty);
      expect((stuck.row, stuck.col), (0, 3), reason: 'nothing mutated');
    });

    test('refuses to go above the first row', () {
      final top = tile('top', row: 0, col: 0);
      expect(grid.moveByDelta(items([top]), top, -1, 0), isEmpty);
    });

    test('downward always finds somewhere, because the grid grows', () {
      final mover = tile('mover', row: 0, col: 0);
      final wall = [for (var r = 1; r < 30; r++) tile('w$r', row: r, col: 0)];

      final moved = grid.moveByDelta(items([mover, ...wall]), mover, 1, 0);

      expect(moved, isNotEmpty);
      expect(mover.row, 30);
    });

    test('a wide tile cannot be moved half off the edge', () {
      final wide = tile('wide', row: 0, col: 1, colSpan: 3);
      expect(grid.moveByDelta(items([wide]), wide, 0, 1), isEmpty);
    });

    test('a move of nothing is not a move', () {
      final one = tile('one', row: 2, col: 2);
      expect(grid.moveByDelta(items([one]), one, 0, 0), isEmpty);
      expect((one.row, one.col), (2, 2));
    });
  });

  group('live reflow while dragging', () {
    Map<String, Cell> at(List<Tile> tiles) =>
        {for (final t in tiles) t.id: (t.row, t.col)};

    void noOverlaps(List<Tile> tiles, Map<String, Cell> layout) {
      final seen = <Cell, String>{};
      for (final t in tiles) {
        final (row, col) = layout[t.id]!;
        expect(row, greaterThanOrEqualTo(0));
        expect(col + t.colSpan, lessThanOrEqualTo(4), reason: t.id);
        for (final cell in grid.cellsFor(row, col, t.colSpan, t.rowSpan)) {
          expect(seen[cell], isNull,
              reason: '${t.id} and ${seen[cell]} both on $cell');
          seen[cell] = t.id;
        }
      }
    }

    test('into a free spot just moves, nothing else does', () {
      final a = tile('a', row: 0, col: 0);
      final b = tile('b', row: 0, col: 1);
      final out = grid.reflow(items([a, b]), at([a, b]), 'a', 2, 3);
      expect(out, {'a': (2, 3), 'b': (0, 1)});
    });

    test('a 1x1 onto a 1x1 swaps them', () {
      final a = tile('a', row: 0, col: 0);
      final b = tile('b', row: 1, col: 2);
      final out = grid.reflow(items([a, b]), at([a, b]), 'a', 1, 2);
      expect(out, {'a': (1, 2), 'b': (0, 0)});
    });

    test('a 2x2 moved up drops the two tiles it covers into the row it left',
        () {
      // Muse at (row 4, col 2) swiped up over the two Photos at (3, 2), (3, 3).
      final photos1 = tile('photos1', row: 3, col: 2);
      final photos2 = tile('photos2', row: 3, col: 3);
      final muse = tile('muse', row: 4, col: 2, colSpan: 2, rowSpan: 2);
      final all = [photos1, photos2, muse];
      final out = grid.reflow(items(all), at(all), 'muse', 3, 2);
      expect(out, {'muse': (3, 2), 'photos1': (5, 2), 'photos2': (5, 3)});
    });

    test('a 2x2 moved left sends the tiles it covers into the columns it left',
        () {
      // Muse at (4, 2) swiped left onto Translate and Week Zine at (4, 0),
      // (4, 1), with two more under them.
      final translate = tile('translate', row: 4, col: 0);
      final zine = tile('zine', row: 4, col: 1);
      final c = tile('c', row: 5, col: 0);
      final d = tile('d', row: 5, col: 1);
      final muse = tile('muse', row: 4, col: 2, colSpan: 2, rowSpan: 2);
      final all = [translate, zine, c, d, muse];
      final out = grid.reflow(items(all), at(all), 'muse', 4, 0);
      expect(out, {
        'muse': (4, 0),
        'translate': (4, 2),
        'zine': (4, 3),
        'c': (5, 2),
        'd': (5, 3),
      });
    });

    test('a 1x1 onto a 2x2 pushes the block down, and what is under it', () {
      // The 2x2 cannot split into the one cell the 1x1 left, so it moves
      // down whole, and carries the row below it along.
      final gemini = tile('gemini', row: 0, col: 0);
      final claude = tile('claude', row: 0, col: 2, colSpan: 2, rowSpan: 2);
      final under = tile('under', row: 2, col: 3);
      final all = [gemini, claude, under];
      final out = grid.reflow(items(all), at(all), 'gemini', 0, 2);
      expect(out, {'gemini': (0, 2), 'claude': (1, 2), 'under': (3, 3)});
      noOverlaps(all, out);
    });

    test('two 2x2s of the same size swap', () {
      final a = tile('a', row: 0, col: 0, colSpan: 2, rowSpan: 2);
      final b = tile('b', row: 0, col: 2, colSpan: 2, rowSpan: 2);
      final out = grid.reflow(items([a, b]), at([a, b]), 'a', 0, 2);
      expect(out, {'a': (0, 2), 'b': (0, 0)});
    });

    test('a 2x2 cannot hang off the right-hand side', () {
      final big = tile('big', row: 0, col: 0, colSpan: 2, rowSpan: 2);
      final out = grid.reflow(items([big]), at([big]), 'big', 0, 3);
      expect(out['big'], (0, 2));
    });

    test('hovering back where it started puts everything back', () {
      final a = tile('a', row: 0, col: 0);
      final b = tile('b', row: 0, col: 1);
      final before = at([a, b]);
      final out = grid.reflow(items([a, b]), before, 'a', 0, 0);
      expect(out, before);
    });

    test('works from the snapshot and leaves it alone', () {
      final a = tile('a', row: 0, col: 0);
      final b = tile('b', row: 0, col: 1);
      final before = at([a, b]);
      final copy = Map.of(before);
      grid.reflow(items([a, b]), before, 'a', 0, 1);
      expect(before, copy);
      expect((a.row, a.col), (0, 0));
    });

    test('never leaves two tiles on one cell, wherever anything is dragged',
        () {
      // A packed page of mixed sizes, every tile dragged to every cell.
      final all = [
        tile('b1', row: 0, col: 0, colSpan: 2, rowSpan: 2),
        tile('s1', row: 0, col: 2),
        tile('s2', row: 0, col: 3),
        tile('s3', row: 1, col: 2),
        tile('s4', row: 1, col: 3),
        tile('s5', row: 2, col: 0),
        tile('b2', row: 2, col: 1, colSpan: 2, rowSpan: 2),
        tile('s6', row: 2, col: 3),
        tile('s7', row: 3, col: 0),
        tile('w1', row: 4, col: 0, colSpan: 2),
        tile('s8', row: 4, col: 2),
        tile('b3', row: 5, col: 2, colSpan: 2, rowSpan: 2),
      ];
      final before = at(all);
      noOverlaps(all, before);
      for (final held in all) {
        for (var row = 0; row < 8; row++) {
          for (var col = 0; col < 4; col++) {
            final out = grid.reflow(items(all), before, held.id, row, col);
            noOverlaps(all, out);
            expect(out.length, all.length);
          }
        }
      }
    });
  });

  group('resizing', () {
    test('growing into free space is allowed', () {
      final one = tile('one', row: 0, col: 0);
      expect(grid.canResize(items([one]), one, 2, 2), isTrue);
    });

    test('growing into a neighbour is not', () {
      // The same invariant as moving, and the easy one to guard on one path
      // and forget on the other.
      final one = tile('one', row: 0, col: 0);
      final neighbour = tile('neighbour', row: 0, col: 1);

      expect(grid.canResize(items([one, neighbour]), one, 2, 1), isFalse);
    });

    test('growing off the edge is not', () {
      final one = tile('one', row: 0, col: 3);
      expect(grid.canResize(items([one]), one, 2, 1), isFalse);
    });

    test('shrinking always fits, being a subset of what it had', () {
      final big = tile('big', row: 0, col: 0, colSpan: 3, rowSpan: 3);
      final crowd = [
        tile('a', row: 0, col: 3),
        tile('b', row: 3, col: 0),
      ];
      expect(grid.canResize(items([big, ...crowd]), big, 1, 1), isTrue);
    });

    test('a span of nothing is refused', () {
      final one = tile('one', row: 0, col: 0);
      expect(grid.canResize(items([one]), one, 0, 1), isFalse);
      expect(grid.canResize(items([one]), one, 1, 0), isFalse);
    });
  });

  group('how tall the page is', () {
    test('counts to the bottom of the lowest tile', () {
      final tiles = [
        tile('a', row: 0, col: 0),
        tile('b', row: 2, col: 0, rowSpan: 3),
      ];
      expect(grid.rowsUsed(items(tiles)), 5);
    });

    test('an empty page has no rows', () {
      expect(grid.rowsUsed(const []), 0);
    });

    test('an unplaced tile does not stretch the page', () {
      expect(grid.rowsUsed(items([tile('nowhere')])), 0);
    });
  });

  group('gaps', () {
    test('are the cells nothing is on', () {
      final tiles = [tile('a', row: 0, col: 0), tile('b', row: 0, col: 2)];
      expect(grid.gaps(items(tiles)), {(0, 1), (0, 3)});
    });

    test('include a hole left behind by a tile that moved away', () {
      // The whole reason positions are stored rather than implied: moving a
      // tile leaves a real hole instead of everything closing up.
      final a = tile('a', row: 0, col: 0);
      final b = tile('b', row: 1, col: 0);
      grid.moveByDelta(items([a, b]), a, 1, 0);

      expect(grid.gaps(items([a, b])), contains((0, 0)));
    });

    test('stop at the bottom of the last row used', () {
      final tiles = [tile('a', row: 0, col: 0)];
      expect(grid.gaps(items(tiles)), {(0, 1), (0, 2), (0, 3)});
    });
  });

  group('pictures sit on the grid like anything else', () {
    test('a picture tile is placed, moved and resized the same way', () {
      // The grid was written to an interface for this reason: none of the
      // geometry asks what it is moving.
      final picture = Tile.image('m-1');
      final app = tile('com.a/M');
      final all = items([app, picture]);
      grid.assignMissingPositions(all);

      expect(picture.placed, isTrue);
      expect(grid.canResize(all, picture, 2, 2), isTrue);
      picture.colSpan = 2;
      picture.rowSpan = 2;
      // And an app cannot then be dropped on top of it.
      expect(
        grid.cellsFor(picture.row, picture.col, 2, 2)
            .contains((app.row, app.col)),
        isFalse,
      );
    });

    test('two tiles of the same picture do not collide', () {
      // They have different ids, so the grid sees two items rather than one it
      // keeps rediscovering.
      final a = Tile.image('m-1');
      final b = Tile.image('m-1');
      expect(a.id, isNot(b.id));
      final all = items([a, b]);
      grid.assignMissingPositions(all);
      expect((a.row, a.col), isNot((b.row, b.col)));
    });
  });
}
