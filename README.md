# By-Pass – Der Sonnensystem-Simulator

By-Pass is an interactive lab for Newtonian physics on iPhone, iPad, Mac and Apple Vision. Place planets with a drag gesture (the gesture sets the launch velocity) and watch them orbit one, two or three suns.

[![Download on the App Store](https://img.shields.io/badge/App_Store-By--Pass-blue?logo=apple)](https://apps.apple.com/de/app/by-pass/id6760612355)

## Features

- Planets with a launch gesture and a live orbit preview (one sun or stationary suns)
- One sun, a binary star or three suns in a Lagrange triangle, orbiting each other or stationary
- Gravity between all planets, procedurally generated planet textures
- The real solar system in its own mode: sizes, distances and positions true to scale, temperature zones with the habitable zone, light travel time and the solar wind bubble; with the 18 round moons, from ours to Triton, and the two of Mars; two fingers tilt the view as on a map
- Real satellites around the Earth on their current orbits: ISS, GPS, geostationary satellites and, with its own switch, Starlink
- The James Webb Space Telescope on its true path around L2, 1.5 million km beyond the Earth
- Fast forward, screenshots and screen recordings to the photo library
- Optional cosmic effects, each with its own switch: shattering planets, tidal forces, comets, asteroid showers, black holes, supernovae, gravitational waves, curved spacetime, a wormhole, antigravity, finger gravity and time reversal
- Liquid Glass control dock, background music with on/off switch
- German and English, no data collection ([privacy policy](https://www.appnoe.de/datenschutzerklaerung.html))

## Screenshots

![](screenshots/01.png)
![](screenshots/02.png)
![](screenshots/03.png)

## Development

Requirements: Xcode 26 or later, iOS/iPadOS 26 deployment target, Swift 6.

```bash
open By-Pass.xcodeproj
```

The `By-Pass` scheme runs the unit tests (`GravityTests`) and the UI tests (`GravityUITests`):

```bash
xcodebuild -project By-Pass.xcodeproj -scheme By-Pass -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Project layout:

| Folder | Content |
|---|---|
| `Graviton/GravityLogic` | Physics model (`GravityModel`), planets, sun and emitter nodes |
| `Graviton/GravityLogic/Effects` | Optional effects: settings, maths, nodes and the engine that runs them |
| `Graviton/SolarSystem` | Solar system mode: orbits, satellites, camera, shaders, scene and its controls |
| `Graviton/Zen` | Scene, view controller, control dock, splash, onboarding, info sheet |
| `GravityTests`, `GravityUITests` | Unit and UI tests |
| `docs` | Privacy policy as published on appnoe.de |

Branching follows git flow: `main`, `develop`, `feature/*`, `fix/*`, `release/*`.

## Release

`scripts/asc.py` talks to the App Store Connect API. The API key (role App Manager) lives in the login keychain as a generic password, service `App Store Connect API`, account = key ID, value = base64 of the `.p8` file; it is never written to disk except as a short-lived temporary copy for `xcodebuild`.

```bash
# read-only check of the API access
scripts/asc.py GET '/v1/apps?filter[bundleId]=de.appnoe.by-pass'
```

1. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` on `release/<version>`, refresh the orbits of the satellites and James Webb with `scripts/update-satellites.sh`, merge into `main` and `develop`, tag.
2. Archive and upload from the tag:

   ```bash
   scripts/asc.py keyfile -- sh -c 'xcodebuild -project By-Pass.xcodeproj -scheme By-Pass -configuration Release \
     -destination generic/platform=iOS -archivePath build/By-Pass.xcarchive archive \
     -allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" \
     -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" &&
   xcodebuild -exportArchive -archivePath build/By-Pass.xcarchive -exportOptionsPlist scripts/ExportOptions.plist \
     -exportPath build/export -allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" \
     -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"'
   ```

3. Store screenshots (iPhone 6.9" and iPad 13"; German, or English with `TEST_RUNNER_BYPASS_LANGUAGE=en`):

   ```bash
   TEST_RUNNER_BYPASS_SCREENSHOTS=1 xcodebuild -project By-Pass.xcodeproj -scheme By-Pass \
     -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' \
     -only-testing:GravityUITests/StoreScreenshotTests -resultBundlePath build/shots.xcresult test
   ```

4. App previews (three videos per device and language; needs ffmpeg and Pillow). Which part of a scene is used is set in `scripts/store-videos.json`:

   ```bash
   scripts/record-store-videos.sh iphone de && scripts/record-store-videos.sh ipad de
   scripts/record-store-videos.sh iphone en effectsMenu learningMode && scripts/record-store-videos.sh ipad en effectsMenu learningMode
   scripts/cut-store-videos.py build/videos build/previews
   ```

5. Create the version, attach the build, release notes and screenshots in App Store Connect (or via the API), then submit for review.

### TestFlight

Test versions are an app of their own, "By-Pass Beta" (`de.appnoe.by-pass.beta`, icon `AppIcon-Beta`), so they can be installed next to the store version. The build configuration `TestFlight` is `Release` with that identifier, name and icon. Use the archive and upload command from step 2 with `-configuration TestFlight` instead of `-configuration Release` and with its own paths, `build/By-Pass-Beta.xcarchive` and `build/export-beta`. When a setting of `Release` changes, change `TestFlight` as well.

## Credits

By-Pass is developed by Appnö GmbH and is based on [Gravity Zen](https://apps.apple.com/us/app/gravity-zen/id1602081846) by Dominik Hauser. Orbits of the planets and moons: JPL ([Standish](https://ssd.jpl.nasa.gov/planets/approx_pos.html), [Horizons](https://ssd.jpl.nasa.gov/horizons/)). Satellite orbits: U.S. Space Command ([Space-Track.org](https://www.space-track.org/documentation)) via [CelesTrak](https://celestrak.org). Path of the James Webb Space Telescope: [NASA/JPL Horizons](https://ssd.jpl.nasa.gov/horizons/), flown until the last refresh, planned for about five years more, brought along by the app and never downloaded. The app brings orbits along and asks for new ones only when satellites are switched on, at most once a day after a successful download and two hours after a refusal, and never in tests: CelesTrak [blocks](https://celestrak.org/usage-policy.php) whoever asks too often.

## Licence

MIT, see [LICENSE](LICENSE).
