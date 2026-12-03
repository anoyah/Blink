# Blink

[简体中文](README.zh-CN.md)

Blink is a native macOS image viewer for quickly browsing folders, inspecting image details, and playing animated images.

**System requirements** · macOS 12.7 or later on Apple Silicon or Intel.

## Features

- Browse with the arrow keys or jump to an image using the filmstrip or thumbnail grid.
- Zoom, pan, rotate, and flip images, compare two images side by side, and inspect EXIF metadata.
- Play GIFs, APNGs, and slideshows. Step through animated images and export the current frame.
- Open images from Finder, by drag and drop, or through the file picker. Request Blink as the default image viewer in Settings.

Decoding support for formats such as JPEG, PNG, HEIC, WebP, and RAW varies by macOS version.

## Install

Download `Blink-<version>.dmg` from **Releases** when a package is available. Open the disk image and drag **Blink.app** to **Applications**. You can also build from source.

Local builds use ad-hoc signing and are not notarized. See the release notes for the signing and notarization status of each distributed build.

## Build from source

You need Xcode 16 or later with the Swift 6 toolchain. Blink has no third-party Swift package dependencies.

```bash
make build   # Build dist/Blink.app
make run     # Build and launch Blink
make test    # Run the ViewerLogic tests
make check   # Run the core tests and build the Debug app
make dmg     # Create dist/Blink-<version>.dmg
```

In Xcode, open `SwiftView.xcodeproj`, select **SwiftView → My Mac**, and press **⌘R**. On Linux, run `swift test --package-path CorePackage` to test the core logic.

## Development and feedback

Report bugs in GitHub Issues with the Blink version, macOS version, chip type, and steps to reproduce. If an image triggers the issue, include a sample you can share publicly.

- [Architecture](Docs/Architecture.md)
- [Xcode development guide](Docs/Xcode.md)
- [Testing checklist](Docs/Testing.md)
- [Release guide](Docs/Releasing.md)
- [Changelog](Docs/CHANGELOG.md)

## License

Blink is licensed under the [MIT License](LICENSE).
