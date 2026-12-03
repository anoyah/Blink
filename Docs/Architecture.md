# Architecture
ViewerLogic: Foundation-only scan, sorting, navigation; independently testable.
OpenFileRouter: routes Finder and SwiftUI open events to one viewer session, deduplicates file events, and handles window reopening.
ViewerModel: main-actor viewer state, lifecycle and generation checks.
ImagePipeline: serial actor, bounded-resolution ImageIO decode, memory and disk caches.
ImageSurface: AppKit view, CoreGraphics drawing, coordinate transforms and events.
ViewerRootView: SwiftUI browser, native toolbar, gallery, filmstrip and controls.
Preferences/Inspector: settings and metadata.
