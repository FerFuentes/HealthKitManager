# Changelog

All notable changes follow [Semantic Versioning](https://semver.org).

## 1.8.0

Hiking. Additive and source-compatible: no existing API or behaviour changed.

### Added
- `LiveWorkout.startOutdoorWorkout(_:)` (watchOS): starts any outdoor workout with its route, such as `.hiking`,
  the same way `startOutdoorRun()` records a run, which now calls it with `.running`.
- `LiveWorkout.end(saving:elevation:)` (watchOS): ends like `end(saving:)` and saves the climb and descent as
  `HKMetadataKeyElevationAscended` and `HKMetadataKeyElevationDescended`.
- `WorkoutElevation`: ascent and descent from altitude readings with hysteresis (3 m by default), the workout
  metadata for them, and `init?(workout:)` to read them back.
- DocC article *Recording a hike*; tests for elevation, the hiking type and hike access.
