import CoreGraphics
import Foundation

/// The window capture macOS had before ScreenCaptureKit. ScreenCaptureKit refuses some
/// windows that are not on screen (full-screen apps on their own Space, with error
/// -3811), and this still returns them.
///
/// Apple marks it obsolete, so it is looked up at run time: should a macOS release
/// remove it, those captures fail as they would without it.
enum LegacyWindowCapture {
    private typealias Function = @convention(c) (CGRect, UInt32, UInt32, UInt32)
        -> Unmanaged<CGImage>?

    private static let function: Function? = {
        guard
            let library = dlopen(
                "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
            let symbol = dlsym(library, "CGWindowListCreateImage")
        else { return nil }

        return unsafeBitCast(symbol, to: Function.self)
    }()

    static var isAvailable: Bool { function != nil }

    /// The window on its own, without its shadow. Video it was not drawing comes out black.
    static func image(of window: CGWindowID) -> CGImage? {
        function?(
            .null,
            CGWindowListOption.optionIncludingWindow.rawValue,
            window,
            CGWindowImageOption.boundsIgnoreFraming.rawValue
        )?.takeRetainedValue()
    }
}
