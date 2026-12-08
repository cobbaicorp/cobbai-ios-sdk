import CoreGraphics

struct WebSafeArea: Equatable {
    var top: Int
    var right: Int
    var bottom: Int
    var left: Int

    static let zero = WebSafeArea(top: 0, right: 0, bottom: 0, left: 0)

    var jsonObject: [String: Int] {
        ["top": top, "right": right, "bottom": bottom, "left": left]
    }

    var orderedJSON: String {
        "{\"top\":\(top),\"right\":\(right),\"bottom\":\(bottom),\"left\":\(left)}"
    }

    static func normalize(_ value: CGFloat) -> Int {
        guard value.isFinite else { return 0 }
        return max(0, Int(value.rounded()))
    }
}

enum SheetGeometry {
    static let maxRegularWidth: CGFloat = 540
    static let topCornerRadius: CGFloat = 16

    static func sheetFrame(
        bounds: CGRect,
        systemInsets: Insets,
        keyboardOverlap: CGFloat,
        regularWidth: Bool
    ) -> CGRect {
        let width = regularWidth ? min(maxRegularWidth, bounds.width) : bounds.width
        let top = systemInsets.top
        let bottomCut = max(0, keyboardOverlap)
        let height = max(0, bounds.height - top - bottomCut)
        return CGRect(x: bounds.minX + (bounds.width - width) / 2, y: bounds.minY + top, width: width, height: height)
    }

    static func webSafeArea(
        bounds: CGRect,
        systemInsets: Insets,
        sheetFrame: CGRect,
        keyboardApplied: Bool
    ) -> WebSafeArea {
        let leftCovered = systemInsets.left - (sheetFrame.minX - bounds.minX)
        let rightCovered = systemInsets.right - (bounds.maxX - sheetFrame.maxX)
        let bottomCovered = systemInsets.bottom - (bounds.maxY - sheetFrame.maxY)

        return WebSafeArea(
            top: 0,
            right: WebSafeArea.normalize(rightCovered),
            bottom: keyboardApplied ? 0 : WebSafeArea.normalize(bottomCovered),
            left: WebSafeArea.normalize(leftCovered)
        )
    }

    static func keyboardOverlap(keyboardFrame: CGRect, bounds: CGRect) -> CGFloat {
        guard
            !keyboardFrame.isNull,
            keyboardFrame.height > 0,
            keyboardFrame.width >= bounds.width * 0.9,
            keyboardFrame.maxY >= bounds.maxY - 1,
            keyboardFrame.minY < bounds.maxY
        else {
            return 0
        }

        return max(0, bounds.maxY - keyboardFrame.minY)
    }

    struct Insets: Equatable {
        var top: CGFloat
        var left: CGFloat
        var bottom: CGFloat
        var right: CGFloat

        static let zero = Insets(top: 0, left: 0, bottom: 0, right: 0)
    }
}
