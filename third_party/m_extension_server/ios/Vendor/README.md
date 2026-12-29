# Vendored iOS extension runtime

These files are copied into the app during `pod install`. The prepare script
checks each SHA-256 and does not download them.

| File | Source | SHA-256 |
| --- | --- | --- |
| `MExtensionServer-ios.jar` | `1Selxo/M-Extension-Server` release `ios-runtime-v11`, commit `221d2220b879e4ff71ccb9b933fe3a719a882f77` | `d9b38ad454556545f8ab1f32e0d5c3bb8bb7f262560efe741ff82bc0e7452a3d` |
| `OpenJDK.xcframework.zip` | `1Selxo/Mangatan` release `embedded-openjdk-ios13-v16` | `f21681caae40e508647e7f18c9082f27fa9aa67ee7f1376725eae528fa2d38cb` |
| `java_bundle-device.zip` | same Mangatan release | `15369b9bb9dfdd400c18c56b30e2f6cf316b81d4e0bae5ddd6b1fe72355c4b0b` |

The previous script downloaded
`kodjodevf/M-Extension-Server` `ios-runtime-v11` and expected SHA-256
`45fd42052750e70663e19ad45669c9cd591df8c89acfcda9a0b15ddd07df57da`.
That repository returns 404, and the Wayback Machine has no snapshot of the
JAR. No surviving copy matched that checksum. The vendored JAR is the
surviving `ios-runtime-v11` artifact, and its checksum matches the
`SHA256SUMS` published with that release.
