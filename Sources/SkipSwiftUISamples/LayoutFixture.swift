// Copyright 2026 Skip
import SkipSwiftUI

/// Exercises a native `Layout`: its cache, proposals, anchors, layout values, unplaced subviews and huge sizes.
public struct LayoutTestFixture: View {
    public init() {
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TrailingColumnLayout(spacing: 10) {
                Color.red.frame(width: 30, height: 20)
                    .accessibilityIdentifier("layout-leading")
                ForEach(0..<2, id: \.self) { index in
                    Color.blue.frame(width: 40, height: 15)
                        .accessibilityIdentifier("layout-trailing-\(index)")
                        .layoutValue(key: IsTrailingKey.self, value: true)
                }
            }
            .frame(width: 200)
            .accessibilityIdentifier("layout-container")

            UnplacedLayout {
                Color.green.frame(width: 20, height: 10)
                    .accessibilityIdentifier("layout-unplaced")
            }

            ScrollView(.horizontal) {
                HugeLayout {
                    Color.orange.frame(width: 20, height: 10)
                        .accessibilityIdentifier("layout-huge")
                }
            }
        }
    }
}

private struct IsTrailingKey: LayoutValueKey {
    static let defaultValue = false
}

private struct OptionalInsetKey: LayoutValueKey {
    static let defaultValue: CGFloat? = 12
}

/// Stacks the trailing subviews against the right edge, and the others on the left.
private struct TrailingColumnLayout: Layout {
    let spacing: CGFloat

    func makeCache(subviews: Subviews) -> [CGSize] {
        return subviews.map { $0.sizeThatFits(.unspecified) }
    }

    private func height(_ sizes: [CGSize]) -> CGFloat {
        return sizes.reduce(-spacing) { $0 + $1.height + spacing }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) -> CGSize {
        return CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: height(cache))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) {
        var y = bounds.minY
        for (subview, size) in zip(subviews, cache) {
            let isTrailing = subview[IsTrailingKey.self]
            subview.place(
                at: CGPoint(x: isTrailing ? bounds.maxX : bounds.minX, y: y),
                anchor: isTrailing ? .topTrailing : .topLeading,
                proposal: ProposedViewSize(size)
            )
            y += size.height + spacing
        }
    }
}

private struct UnplacedLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        return CGSize(width: 100, height: 50)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    }
}

private struct HugeLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        return CGSize(width: proposal.width ?? .greatestFiniteMagnitude, height: 30)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: CGPoint(x: subview[OptionalInsetKey.self] ?? 0, y: 0), proposal: .unspecified)
        }
    }
}
