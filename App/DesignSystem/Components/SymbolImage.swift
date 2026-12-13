// SymbolImage (docs/02 mục 4.19): dùng `name` nếu máy có, không thì `fallback`, cuối cùng "waveform".
// Mọi biểu tượng lấy từ catalog hoặc scenes đều qua view này. Chỉnh cỡ bằng `.font(.system(size:))` ở nơi dùng.

import SwiftUI
import UIKit

struct SymbolImage: View {
    let name: String
    let fallback: String

    private static var cache: [String: String] = [:]

    init(name: String, fallback: String = "waveform") {
        self.name = name
        self.fallback = fallback
    }

    /// Tên symbol dùng thực tế.
    static func resolve(name: String, fallback: String) -> String {
        let key = "\(name)|\(fallback)"
        if let cached = cache[key] { return cached }
        let result: String
        if UIImage(systemName: name) != nil {
            result = name
        } else if UIImage(systemName: fallback) != nil {
            result = fallback
        } else {
            result = "waveform"
        }
        cache[key] = result
        return result
    }

    var body: some View {
        Image(systemName: SymbolImage.resolve(name: name, fallback: fallback))
    }
}

struct SymbolImage_Previews: PreviewProvider {
    static var previews: some View {
        HStack(spacing: 20) {
            SymbolImage(name: "moon.zzz", fallback: "moon")
            SymbolImage(name: "khong.co.symbol.nay", fallback: "heart")
            SymbolImage(name: "khong.co.1", fallback: "khong.co.2")
        }
        .font(.system(size: 30))
        .foregroundStyle(NoizeColor.accent)
        .padding()
        .background(AppBackground())
    }
}
