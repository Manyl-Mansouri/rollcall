# Release 1.1 (notes and steps)

`./build.sh --release` makes `build/Rollcall-1.1.zip`, for Apple silicon and Intel.

Without a **Developer ID Application** certificate the app is signed for no one in particular, and macOS refuses to open it at first: people have to go to System Settings > Privacy & Security and choose Open Anyway. To avoid that, create the certificate (Apple Developer account > Certificates), run `./build.sh --release` again (it finds the certificate by itself), then notarize:

```bash
xcrun notarytool submit build/Rollcall-1.1.zip --keychain-profile <profile> --wait
xcrun stapler staple build/Rollcall.app
ditto -c -k --keepParent build/Rollcall.app build/Rollcall-1.1.zip
```

Then publish the zip as release `v1.1` and add the download to the README.

## Notes for the release page

The first download of Rollcall, for macOS 15 or later.

- CPU, memory, GPU and disk use of this Mac and any Mac, Linux or Windows machine you can reach over SSH, with nothing to install on them.
- The panel opens by itself the first time, with a button to add your first machine.
- Checks every ten seconds and redraws only when something changes, to stay light.

Tested on Apple silicon. The Intel half is built but hasn't been run on an Intel Mac.
