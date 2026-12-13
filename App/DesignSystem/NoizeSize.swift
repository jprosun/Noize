// Kích thước cố định (docs/02 mục 3.5).

import UIKit

enum NoizeSize {
    static let hitTarget: CGFloat = 44
    static let roundButton: CGFloat = 40
    static let roundButtonLarge: CGFloat = 48
    static let chipHeight: CGFloat = 34
    static let tileHeight: CGFloat = 92
    static let tabBarHeight: CGFloat = 66
    static let miniPlayerHeight: CGFloat = 58
    static let tileIcon: CGFloat = 26
    static let layerIcon: CGFloat = 19
    static let layerIconCircle: CGFloat = 34

    /// Máy thấp (iPhone SE): chiều cao màn hình dưới 700 pt. Dùng để chọn cỡ gọn.
    static var isCompactHeight: Bool { UIScreen.main.bounds.height < 700 }
}
