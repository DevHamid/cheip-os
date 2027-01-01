# Cheip Bridge

Android apps without a second Android under them. An app is one process of
Cheip OS: its window in our compositor, its icon on our home, in the same
sandbox as the Linux apps of the Store. Nothing runs when none is open. Since
0.6.49 it is the only way Android apps run here (Waydroid is gone). The plan
and the measurements on phones are in #357.

## The engine

[Android Translation Layer](https://gitlab.com/android_translation_layer/android_translation_layer)
(ART and the Android calls on plain Linux), from
[nexumia-de's fork](https://github.com/nexumia-de/android_translation_layer),
which is made for Linux phones. We build it ourselves at a fixed commit, for
32 and 64-bit ARM, with a few fixes of our own:

| | |
|---|---|
| `packaging/bridge/` | the four packages, the commits and our patches |
| `tools/bridge_build.sh`, Actions > Bridge engine | the build, in an Alpine container |
| `tools/bridge_engine_test.sh` | opens free apps with it and taps around in them |
| `system/bridge/<arch>.list` | the packages phones take, each with its checksum |

A phone downloads them with its first Android app, from the release
`bridge-engine`, and installs only files whose checksum is in the list that
came with its signed Cheip OS. To move to a new engine: change the commits,
let the workflow pass, copy its `LIST` lines into the lists.

## The shell

| | |
|---|---|
| `shell/src/bridge.rs` | install, list, open, remove, apps that come from a store |
| `shell/src/apk_res.rs` | an app's name and icon out of its resource table |
| `ctl_wl.rs`, `spawn_app` | the sandbox and the variables an app starts with |
| `ctl_store.rs` | the Store: F-Droid's apps, WhatsApp, Instagram Lite |
| `cheip-helper bridge add` / `del` | the engine's packages |
| `cheip-helper android-old size` / `remove` | what Waydroid left on a phone |

An app is `linux.bridge.<package>` for the shell. Its APK, name and icon are in
`~/.local/share/cheip-bridge/<package>/`, its data in
`~/.local/share/cheip-apps/linux.bridge.<package>/`. If it closes at once, the
reason is in `cheip-app-linux.bridge.<package>.log` in `$XDG_RUNTIME_DIR`.

F-Droid, Aurora Store and a few other stores install apps in their own folder:
the shell takes each from there and puts it on the home (`watch_store`). Other
apps cannot do that.

## Missing

- Google Play services
- notifications of an app that is closed
- one ART cache for all apps, not one each
