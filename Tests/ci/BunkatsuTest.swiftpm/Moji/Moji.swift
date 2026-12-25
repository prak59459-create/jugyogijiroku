import Foundation
import Suuji

public enum Moji {
    public static func result() -> String {
        let answer = Suuji(6).times(7)
        return "\(answer)"
    }
}
