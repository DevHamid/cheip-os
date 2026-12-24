# Decisions

Format: `<repo>/<path> - <per-hunk choice> - <why>`.

Merge: ancestor = AOSP `android-13.0.0_r75`, ours = LineageOS `lineage-20.0`,
theirs = GrapheneOS `2023100300`. Every file here is a hunk the 3-way merge
could not settle on its own; the choice is recorded, not just the result.

## Android 13 base - 12 files, 17 hunks, all resolved

| file | hunk choice | why |
|---|---|---|
| `bionic/libc/Android.bp` | ours | GrapheneOS deletes the `libc_scudo_product_variables` line; LineageOS moves it under `multilib`. Keeping LineageOS' structure keeps libc32 scudo config; the deletion is GrapheneOS build hygiene, not part of the compat layer. |
| `frameworks/base/core/java/android/app/Notification.java` | both | LineageOS migrated to the type-safe `getParcelableArray(key, Class)`; GrapheneOS added the `EXTRA_MESSAGING_PERSON` icon visit. Neither replaces the other: keep the person block, keep the type-safe call. |
| `frameworks/base/core/java/android/permission/PermissionManager.java` | both | LineageOS adds location-provider package names in the same loop; GrapheneOS skips non-system packages. Both are additive filters over the same map - apply LineageOS' loops, then GrapheneOS' block. |
| `frameworks/base/core/res/res/values/config.xml` | both | Different resources: LineageOS `config_biometric_protected_packages`, GrapheneOS Google-app accelerator flags + `config_gnssPsdsType`. No name collision. |
| `frameworks/base/core/res/res/values/symbols.xml` | both | Same split as `config.xml`; the private resource ids are disjoint. |
| `.../ExternalStorageProvider.java` | both | LineageOS added `REVOKE_URI_PERMISSION_CALL`, GrapheneOS added `EXTERNAL_STORAGE_PROVIDER_METHOD_CONVERT_DOC_ID_TO_PATH`. Different `case` arms; the constant lives in `android.app.StorageScope`, which this layer copies as NEW. |
| `.../KeyguardPinBasedInputView.java` | ours | Only difference is the digit-to-index mapping helper (`getNumberIndex` vs `digitToViewIndexMap`). Lock-screen input is not part of the Play layer. |
| `.../KeyguardViewMediator.java` (2 hunks) | ours, ours | GrapheneOS' side is `ExtSettings.AUTO_REBOOT_TIMEOUT` - a GrapheneOS product feature, and its import pulls `android.ext.settings` which this layer does not ship. Take LineageOS for both hunks so the import and the use stay consistent. |
| `.../AppsFilterImpl.java` | both | LineageOS forces microG-signed packages queryable, GrapheneOS forces GMS apps. Both are extra `||` terms on the same predicate; the GMS term is what the Play layer needs. |
| `.../GnssLocationProvider.java` (4 hunks) | ours x4 | All four are GrapheneOS PSDS/AGPS privacy gating (`isPsdsEnabled`, `ExtSettings.isStandardGnssPsds`, blanking the AGPS set-id) - unrelated to Play compat and dependent on `android.ext.settings`, which the layer does not carry. LineageOS' `isAssistedGpsEnabled` path is kept in all four so the helper stays defined. |
| `.../GrantPermissionsActivity.java` (2 hunks) | theirs, theirs+LineageOS guard | GrapheneOS filters the requested permissions before the view model is built and finishes early when nothing is left; that filter is the permission UI the sandboxed apps depend on. Hunk 2 takes GrapheneOS' view-model input (`requestedPermissionsForViewModel`) but keeps LineageOS' `if (!mDelegated)` guard around the observer. |
| `.../DownloadProvider.java` | both | LineageOS renames the `values` local to `check`; GrapheneOS adds the `COLUMN_NOTIFICATION_CLASS` removal Play Store needs during self-update. Keep LineageOS' naming and insert the GrapheneOS removal with its comment. |

Rule used: GrapheneOS side wins where the hunk is compat behaviour (permissions,
queryability, the columns Play Store touches); LineageOS side wins where the hunk
is a GrapheneOS product feature the layer does not ship (`android.ext.settings`
dependants). Additive hunks on disjoint symbols keep both.

Verified: `make-layer.sh` consumes these 12 files and reports
`layer: 280 files, 299 skipped, 12 were conflicts, 0 missing`. Compilation is
NOT verified - that needs the full build.
