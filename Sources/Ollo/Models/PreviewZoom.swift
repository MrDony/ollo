import Foundation

/// How the library preview is magnified and where it has been dragged to. Points are
/// measured from the middle of the preview, y downwards.
struct PreviewZoom: Equatable {
    static let range: ClosedRange<CGFloat> = 1...8

    /// 1 fits the whole picture.
    private(set) var scale: CGFloat = 1
    private(set) var offset: CGSize = .zero

    var isZoomed: Bool { scale > 1 }

    /// The size of a picture fitted inside the preview.
    static func fitted(_ picture: CGSize, in view: CGSize) -> CGSize {
        guard picture.width > 0, picture.height > 0 else { return view }
        let ratio = min(view.width / picture.width, view.height / picture.height)
        return CGSize(width: picture.width * ratio, height: picture.height * ratio)
    }

    /// Magnifies keeping whatever is under `point` where it is.
    mutating func zoom(by factor: CGFloat, at point: CGPoint = .zero, picture: CGSize, view: CGSize) {
        let new = min(Self.range.upperBound, max(Self.range.lowerBound, scale * factor))
        let ratio = new / scale
        offset = CGSize(
            width: point.x - (point.x - offset.width) * ratio,
            height: point.y - (point.y - offset.height) * ratio)
        scale = new
        clamp(picture: picture, view: view)
    }

    mutating func pan(by delta: CGSize, picture: CGSize, view: CGSize) {
        offset.width += delta.width
        offset.height += delta.height
        clamp(picture: picture, view: view)
    }

    /// The picture cannot be dragged further than its own edge.
    private mutating func clamp(picture: CGSize, view: CGSize) {
        let shown = Self.fitted(picture, in: view)
        let x = max(0, (shown.width * scale - view.width) / 2)
        let y = max(0, (shown.height * scale - view.height) / 2)
        offset = CGSize(
            width: min(x, max(-x, offset.width)), height: min(y, max(-y, offset.height)))
    }
}
