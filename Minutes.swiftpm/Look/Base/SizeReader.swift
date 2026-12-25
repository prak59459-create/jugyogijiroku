import SwiftUI

/// 置ける大きさを、中身に渡す。
/// 中身の大きさを測って並べ方を決めると、並べるたびに大きさがわずかに変わり、並べ直しが終わらずに固まることがある。ここでは、中身に関係なく決まる大きさだけを渡す。
public struct SizeReader<Content: View>: View {
    var content: (CGSize) -> Content

    public init(@ViewBuilder content: @escaping (CGSize) -> Content) { self.content = content }

    public var body: some View {
        GeometryReader { place in
            content(place.size).frame(width: place.size.width, height: place.size.height)
        }
    }
}
