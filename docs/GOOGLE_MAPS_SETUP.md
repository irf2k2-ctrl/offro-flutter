# Google Maps location picker - key setup (Add / Edit Store)

The Add / Edit Store screen has a **Pick on map** button. It needs ONE map key per platform in the app, and the server's existing key for
search and address lookup. **No key is stored in this repository.** Without a key the app builds and runs normally; only the map tiles stay blank.

## Which key goes where

| Key | Used by | Where it lives | Google Cloud restriction |
|---|---|---|---|
| **Android Maps key** | the map inside the Android app | `GOOGLE_MAPS_ANDROID_API_KEY` environment variable (CI) or `android/local.properties` (git-ignored) | API: **Maps SDK for Android** only. Application: **Android apps** -> package `com.offro.app` + the SHA-1 of your upload key AND of the Google Play app-signing key |
| **iOS Maps key** | the map inside the iOS app | `GOOGLE_MAPS_IOS_API_KEY` in `ios/Flutter/Secrets.xcconfig` (git-ignored) or the Codemagic secret variable of the same name | API: **Maps SDK for iOS** only. Application: **iOS apps** -> bundle id `com.mibtech.offro` |
| **Server key** (already exists) | backend `GOOGLE_MAPS_API_KEY` (Railway): Places search, place details, reverse geocoding | Railway environment variable of the **staging** backend (and, later and separately, production) | APIs: **Places API (New)** + **Geocoding API**. Application: none (Railway has no fixed IP); API restriction only |

Never put the server key in the app and never reuse one key for Android + iOS + server: each is restricted differently.
Staging and Production must keep their own server key values; this change does not touch either environment's variables.

## Steps (staging)

1. Google Cloud console -> project OFFRO -> **APIs & Services -> Credentials -> Create credentials -> API key** (twice: Android, iOS). Apply the restrictions in the table.
2. **Android, local build:** add one line to `android/local.properties` (the file Flutter already creates; it is git-ignored):
   `GOOGLE_MAPS_ANDROID_API_KEY=<your Android Maps key>`
   Windows `.cmd` build scripts: `set GOOGLE_MAPS_ANDROID_API_KEY=<key>` before `flutter build apk` also works.
3. **iOS, Codemagic:** Codemagic -> app -> Environment variables -> add `GOOGLE_MAPS_IOS_API_KEY` (secure). The new build step writes `ios/Flutter/Secrets.xcconfig` from it.
   **iOS, local Mac:** create `ios/Flutter/Secrets.xcconfig` containing `GOOGLE_MAPS_IOS_API_KEY=<your iOS Maps key>` (git-ignored).
4. **Backend (Railway, staging):** nothing new if `GOOGLE_MAPS_API_KEY` is already set and its project has **Places API (New)** and **Geocoding API** enabled. The server key must allow both APIs.
5. Run `flutter pub get` (adds `google_maps_flutter`, updates `pubspec.lock`), then build.

## Behaviour without keys / permissions

* No Android/iOS key: the picker opens, shows "The map could not be loaded..." after 12 s, search still works (it is server-side) but the pin cannot be placed visually.
* No server key / Places not enabled: search shows "Search is unavailable..."; tapping the map still works (the address of a tapped spot comes from the existing `/reverse-geocode`).
* Location permission denied / GPS off: a message is shown; the merchant can still search or tap the map.
