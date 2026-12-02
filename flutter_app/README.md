# Remote Monitor Flutter

Flutter client for the existing Supabase signaling project. Viewer creates a nine digit invitation code and QR. Multiple Share installations can join the same Viewer room; each stream and control channel is keyed by its own `shareId`.

## Run

1. Install Flutter and Android Studio (Android SDK), or Visual Studio with the Desktop development with C++ workload (Windows desktop).
2. Open this folder in VS Code and install the Flutter and Dart extensions.
3. Run `flutter pub get` and then `flutter run -d windows` or `flutter run -d <android-device>`.
4. Configure a production TURN server using Dart defines if clients must connect across restrictive networks:

```powershell
flutter run -d windows --dart-define=TURN_URL=turn:turn.example.com:3478 --dart-define=TURN_USERNAME=... --dart-define=TURN_CREDENTIAL=...
```

The bundled Supabase URL and publishable key are the same public client settings as the existing web app. Supabase Realtime authorization and rate limits should be configured before public release.

## Current app behavior

- Email/password sign-in through Supabase Auth, then select Viewer or Share.
- Viewer displays its invite QR/code and a separate tile for each connected Share device.
- Share scans a Viewer QR or enters its code, then requests operating-system screen capture permission.
- Share shows one clear consent dialog before each sharing session. During that active session, anyone with the invite code can view the screen, and Windows viewers can use mouse/keyboard plus shutdown/restart without another host-side prompt. Stopping the session revokes these app-level permissions.
- Screen capture remains subject to the operating system's own consent dialog and source picker; the app cannot grant or suppress OS-level recording permissions on the user's behalf.
- On Android, screen sharing starts an Android MediaProjection session and a visible foreground notification. Android can stop screen capture if the user ends the projection from system UI; keep the notification visible while sharing.
- Viewer can freeze/resume an incoming frame, request mouse/keyboard control, send text, and request Windows shutdown/restart. Shutdown/restart has a second local confirmation and a 30 second delay.
- Windows mouse/keyboard injection is implemented with `SendInput`. Android/iOS Share can stream the display, but this prototype does not inject remote input into the phone operating system.

## Store preparation still required

- Android: configure Android Studio/SDK, set the final application ID and signing key, test capture and background behavior on physical devices, and verify the Play target API at submission time. Screen sharing must remain visible and user initiated; privacy policy, Data Safety and store listing are not included yet. Android Share streams its screen, but remote mouse/keyboard injection and remote shutdown/restart are not implemented for Android.
- iOS: generate the iOS project on macOS with Xcode. Whole-device sharing requires a ReplayKit Broadcast Upload Extension and App Group wiring; this repository does not yet contain that extension. Test the explicit recording indicator and consent flow on physical devices before App Store submission.
- Configure a production TURN service, lock down Supabase Realtime policies, add connection expiry/rate limits, and test the app on physical Windows/Android/iOS devices before release.

This is an implementation scaffold, not a signed or store-ready release. Apple requires explicit consent and a clear indicator when recording or streaming user activity. Google Play requires new apps and updates to target API 36 from August 31, 2026; verify policy and target changes again when preparing the release.
