import MinutesArt
import SwiftUI

/// 着せかえを選ぶ所に並べる、デザインの見本。選んでいるものは動く。
public struct DesignPoster: View {
    var design: Design
    var isNight: Bool
    var isSelected: Bool

    public init(design: Design, isNight: Bool, isSelected: Bool) {
        self.design = design
        self.isNight = isNight
        self.isSelected = isSelected
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if isSelected { ArtView("poster", of: design, isNight: isNight) } else { ArtImage("poster", of: design, isNight: isNight) }
            }
            .aspectRatio(1.5, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(.rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isSelected ? Paper.accent : Paper.rule, lineWidth: isSelected ? 4 : 1) }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(design.name).font(Look.shared.font(21, relativeTo: .title3, of: design))
                if isSelected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Paper.accent) }
            }
            Text(design.phrase).font(.look(.footnote)).foregroundStyle(Paper.faint)
        }
        .foregroundStyle(Paper.ink)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(design.name + "。" + design.phrase)
        .accessibilityAddTraits(isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}
