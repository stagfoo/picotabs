/// Grid coordinate maths for a page of tiles.
///
/// Ported from picopages, where the shape of it was settled by use. The one
/// decision everything else follows from: a tile has a real, stored (row, col)
/// rather than a position implied by its place in a list.
///
/// That is what a flow or packing layout cannot do. Move a tile away from a
/// spot in one of those and everything reflows to close the gap, so "leave this
/// cell empty" is not a thing you can say. Here it is the default.
///
/// There is no maximum row. The grid grows downward as far as tiles are placed.
///
/// Pure Dart — no Flutter — so every rule about fitting, moving and resizing is
/// checked without laying anything out.
library;

/// A cell, as (row, column).
typedef Cell = (int, int);

/// Anything that can sit on the grid.
///
/// An interface rather than a concrete class because a page holds apps today
/// and will hold folders and widgets later, and none of the geometry cares
/// which it is moving.
abstract class GridItem {
  String get id;
  int get row;
  set row(int value);
  int get col;
  set col(int value);
  int get colSpan;
  set colSpan(int value);
  int get rowSpan;
  set rowSpan(int value);

  /// Where an item sits before it has been given a real position.
  static const unplaced = -1;

  bool get placed => row >= 0 && col >= 0;
}

class GridPlacement {
  const GridPlacement({this.crossAxisCount = 4});

  final int crossAxisCount;

  /// Every cell a footprint covers.
  Set<Cell> cellsFor(int row, int col, int colSpan, int rowSpan) {
    final cells = <Cell>{};
    for (var r = row; r < row + rowSpan; r++) {
      for (var c = col; c < col + colSpan; c++) {
        cells.add((r, c));
      }
    }
    return cells;
  }

  bool _fits(Set<Cell> occupied, int row, int col, int colSpan, int rowSpan) {
    if (row < 0 || col < 0) return false;
    if (col + colSpan > crossAxisCount) return false;
    return cellsFor(row, col, colSpan, rowSpan)
        .every((cell) => !occupied.contains(cell));
  }

  Set<Cell> _occupiedExcept(List<GridItem> items, String exceptId) {
    final occupied = <Cell>{};
    for (final other in items) {
      if (other.id == exceptId || !other.placed) continue;
      occupied.addAll(
        cellsFor(other.row, other.col, other.colSpan, other.rowSpan),
      );
    }
    return occupied;
  }

  /// Whether [item] could become [newColSpan] x [newRowSpan] where it stands.
  ///
  /// Resizing needs the same collision check as moving — it is easy to guard
  /// one and forget the other, and growing a tile straight into its neighbour
  /// breaks the same invariant either way.
  bool canResize(
    List<GridItem> items,
    GridItem item,
    int newColSpan,
    int newRowSpan,
  ) {
    if (newColSpan < 1 || newRowSpan < 1) return false;
    if (item.col + newColSpan > crossAxisCount) return false;
    final wanted = cellsFor(item.row, item.col, newColSpan, newRowSpan);
    final occupied = _occupiedExcept(items, item.id);
    return wanted.every((cell) => !occupied.contains(cell));
  }

  /// Gives a real position to anything that has not got one, first fit.
  ///
  /// Placed items are left exactly where they are: an app arriving because it
  /// was installed must not rearrange a page somebody built.
  List<GridItem> assignMissingPositions(List<GridItem> items) {
    final occupied = <Cell>{};
    for (final item in items) {
      if (item.placed) {
        occupied.addAll(
          cellsFor(item.row, item.col, item.colSpan, item.rowSpan),
        );
      }
    }

    final placed = <GridItem>[];
    for (final item in items.where((item) => !item.placed)) {
      var row = 0;
      var col = 0;
      while (!_fits(occupied, row, col, item.colSpan, item.rowSpan)) {
        col++;
        if (col >= crossAxisCount) {
          col = 0;
          row++;
        }
      }
      item.row = row;
      item.col = col;
      occupied.addAll(cellsFor(row, col, item.colSpan, item.rowSpan));
      placed.add(item);
    }
    return placed;
  }

  /// Moves [item] one step in a direction, jumping past anything in the way.
  ///
  /// Not a swap and not a single-cell nudge. It scans cell by cell in the
  /// direction asked for and lands on the first spot the item's own footprint
  /// actually fits in, however far that is — so a tile boxed in on one side
  /// does not need everything around it relocated first just to get past.
  ///
  /// Returns what it moved, or nothing if the scan ran off the grid. Left,
  /// right and up are bounded and can fail; down cannot, because the grid grows
  /// and the occupied set is finite, so a free row always exists eventually.
  List<GridItem> moveByDelta(
    List<GridItem> items,
    GridItem item,
    int dRow,
    int dCol,
  ) {
    if (dRow == 0 && dCol == 0) return const [];
    final occupied = _occupiedExcept(items, item.id);

    var row = item.row;
    var col = item.col;
    while (true) {
      row += dRow;
      col += dCol;
      if (row < 0 || col < 0 || col + item.colSpan > crossAxisCount) {
        return const [];
      }
      if (_fits(occupied, row, col, item.colSpan, item.rowSpan)) {
        item.row = row;
        item.col = col;
        return [item];
      }
    }
  }

  /// The whole page's layout with [dragId] held at ([row], [col]).
  ///
  /// Live reflow, the way a phone's home screen does it: whatever the held
  /// tile lands on gets out of its way, rather than the drop being refused.
  ///
  /// Always worked out from [from], the positions as they were when the drag
  /// began, never from the last preview. Hovering back over where a tile
  /// started then puts everything back exactly, and a finger wavering on a
  /// cell boundary cannot walk the page somewhere new one preview at a time.
  ///
  /// The rules, in order:
  ///
  /// 1. The held tile takes its target cells. The target is clamped onto the
  ///    grid, so a wide tile cannot hang off the right-hand side.
  /// 2. Anything it now covers is displaced, and first tries the cells the
  ///    held tile left behind, in reading order (left to right, top to
  ///    bottom). A 1x1 dropped on a 1x1 is the simplest case of this: the
  ///    other tile lands in the one cell that was vacated, so they swap. Two
  ///    1x1s under a 2x2 that moved sideways fill the two columns it left.
  /// 3. Whatever does not fit there (a 2x2 cannot split into the single cell a
  ///    1x1 vacated) is pushed straight down, below whatever pushed it, and
  ///    anything that lands on in turn is pushed below it, until nothing
  ///    overlaps. Pushes only ever go down, so it always settles.
  ///
  /// Returns every item's position by id. [from] is not changed.
  Map<String, Cell> reflow(
    List<GridItem> items,
    Map<String, Cell> from,
    String dragId,
    int row,
    int col,
  ) {
    final byId = {
      for (final item in items)
        if (from.containsKey(item.id)) item.id: item,
    };
    final pos = Map<String, Cell>.of(from);
    final held = byId[dragId];
    final origin = from[dragId];
    if (held == null || origin == null) return pos;

    final target = (
      row < 0 ? 0 : row,
      col.clamp(0, crossAxisCount - held.colSpan),
    );
    if (target == origin) return pos;

    Set<Cell> footprint(String id, Cell at) {
      final item = byId[id]!;
      return cellsFor(at.$1, at.$2, item.colSpan, item.rowSpan);
    }

    bool overlaps(String a, String b) =>
        footprint(a, pos[a]!).any(footprint(b, pos[b]!).contains);

    int reading(String a, String b) {
      final byRow = pos[a]!.$1.compareTo(pos[b]!.$1);
      return byRow != 0 ? byRow : pos[a]!.$2.compareTo(pos[b]!.$2);
    }

    // 1. The held tile takes its spot.
    pos[dragId] = target;
    final claimed = footprint(dragId, target);
    final displaced = [
      for (final id in pos.keys)
        if (id != dragId && footprint(id, pos[id]!).any(claimed.contains)) id,
    ]..sort(reading);
    if (displaced.isEmpty) return pos;

    // 2. Into the space it left, in reading order.
    final free = footprint(dragId, origin).difference(claimed);
    final anchors = free.toList()
      ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    final leftover = <String>[];
    for (final id in displaced) {
      Cell? spot;
      for (final anchor in anchors) {
        if (anchor.$2 + byId[id]!.colSpan > crossAxisCount) continue;
        if (footprint(id, anchor).every(free.contains)) {
          spot = anchor;
          break;
        }
      }
      if (spot == null) {
        leftover.add(id);
        continue;
      }
      pos[id] = spot;
      free.removeAll(footprint(id, spot));
      anchors.removeWhere((anchor) => !free.contains(anchor));
    }

    // 3. Down, cascading.
    void push(String id, String by) {
      pos[id] = (pos[by]!.$1 + byId[by]!.rowSpan, pos[id]!.$2);
      final hit = [
        for (final other in pos.keys)
          if (other != id && other != dragId && overlaps(other, id)) other,
      ]..sort(reading);
      for (final other in hit) {
        // An earlier push in this loop may already have carried it clear.
        if (overlaps(other, id)) push(other, id);
      }
    }

    for (final id in leftover) {
      if (overlaps(id, dragId)) push(id, dragId);
    }
    return pos;
  }

  /// The first row with nothing on it, which is how tall a page has to be.
  int rowsUsed(List<GridItem> items) {
    var rows = 0;
    for (final item in items) {
      if (!item.placed) continue;
      final bottom = item.row + item.rowSpan;
      if (bottom > rows) rows = bottom;
    }
    return rows;
  }

  /// Every cell on a page that has nothing in it, down to [rowsUsed].
  ///
  /// Used to show the gaps while arranging: an empty cell is a real place you
  /// can put something, and it is worth being able to see them.
  Set<Cell> gaps(List<GridItem> items) {
    final occupied = <Cell>{};
    for (final item in items) {
      if (!item.placed) continue;
      occupied.addAll(
        cellsFor(item.row, item.col, item.colSpan, item.rowSpan),
      );
    }
    final out = <Cell>{};
    for (var row = 0; row < rowsUsed(items); row++) {
      for (var col = 0; col < crossAxisCount; col++) {
        if (!occupied.contains((row, col))) out.add((row, col));
      }
    }
    return out;
  }
}
