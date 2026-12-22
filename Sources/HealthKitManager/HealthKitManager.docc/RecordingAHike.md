# Recording a hike

Record an outdoor hike on Apple Watch with its route, and save its climb and descent on the workout.

## Overview

A hike records exactly like an outdoor run: same access, same live session, same route builder. Three things differ:
the activity type is `HKWorkoutActivityType.hiking`, the route usually runs for hours, and the saved workout should
carry how far it climbed and descended (`HKMetadataKeyElevationAscended` and `HKMetadataKeyElevationDescended`), which
Health and Fitness show on the workout.

## Ask for access once

A hike needs what a run needs: to save the workout and its route, and to read heart rate, energy and walking
distance. `OutdoorRunAccess` asks for exactly that, at the moment the member first chooses a hike:

```swift
guard try await OutdoorRunAccess().requestIfNeeded() == .allowed else { return }
```

## Start and feed the route

`LiveWorkout.startOutdoorWorkout(_:)` starts any outdoor workout with a route builder; pass `.hiking`. It never asks
for access, so no sheet can appear once the hike is under way. Feed it locations as they arrive; fixes worse than
50 m and any before the start are left out:

```swift
let hike = LiveWorkout { metrics in
    // metrics.distanceMeters, metrics.heartRate, metrics.activeCalories, metrics.paceSecondsPerMeter
}
try await hike.startOutdoorWorkout(.hiking)
try await hike.addRouteLocations(fixes)
```

`start(.hiking, isIndoor: false)` also records a hike, outdoor and with the type set, but asks for access as it starts
and records no route. On iPhone, `WatchWorkoutLauncher.start(.hiking, isIndoor: false)` opens the watch app into one.

## Count the climb

`WorkoutElevation` turns altitude readings into ascent and descent with a hysteresis, 3 m by default: a change counts
only once the altitude has moved that far from the last counted level, so barometric noise never adds up to a climb.

```swift
var elevation = WorkoutElevation()
for await reading in altitudeReadings { elevation.record(altitude: reading.altitude) }
```

When the altitude comes from a tracker that already counts ascent and descent, pass its totals to
`WorkoutElevation(ascended:descended:)` instead.

## End and save

`end(saving:elevation:)` ends the workout like `end(saving:)` and, when saving, adds the elevation metadata before the
workout is finished:

```swift
try await hike.end(saving: true, elevation: elevation)
```

Read it back from any saved workout with `WorkoutElevation(workout:)`, which is `nil` when the workout has none.
