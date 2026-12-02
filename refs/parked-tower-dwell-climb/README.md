# Parked: tower dwell/climb motion

These files are the two-state dwell/climb tower motion, set aside until real levels and combat exist.

They were split out of the uncommitted tower work on 2026-12-02 so the 320×108 window enlargement could be committed on its own.

To restore this motion later, copy the three files back over the live project:

- `tower.gd` → `scripts/tower/tower.gd`
- `test_tower.gd` → `tests/test_tower.gd`
- `tower.json` → `data/tower.json`

`scenes/main.tscn` already has the 320×108 layout and does not need to be restored from here.
