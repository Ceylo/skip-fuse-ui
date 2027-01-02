// Copyright 2026 Skip
#if !ROBOLECTRIC && canImport(CoreGraphics)
import CoreGraphics
#endif
import SkipBridge
import SkipUI

public protocol Layout : Animatable {
    associatedtype Cache = Void
    typealias Subviews = LayoutSubviews

    func makeCache(subviews: Self.Subviews) -> Self.Cache
    func updateCache(_ cache: inout Self.Cache, subviews: Self.Subviews)
    func sizeThatFits(proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGSize
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache)
    /// Compose asks no container for its explicit guides, so these are never called.
    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat?
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat?
}

extension Layout {
    public func updateCache(_ cache: inout Self.Cache, subviews: Self.Subviews) {
        cache = makeCache(subviews: subviews)
    }

    public func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat? {
        return nil
    }

    public func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat? {
        return nil
    }

    public func callAsFunction<V>(@ViewBuilder _ content: () -> V) -> some View where V : View {
        return LayoutView(layout: self, content: content())
    }
}

extension Layout where Self.Cache == () {
    public func makeCache(subviews: Self.Subviews) -> Self.Cache {
        return ()
    }
}

struct LayoutView<L, Content> where L : Layout, Content : View {
    let layout: L
    let content: Content
}

extension LayoutView : View {
    typealias Body = Never
}

extension LayoutView : SkipUIBridging {
    var Java_view: any SkipUI.View {
        let layout = UncheckedSendableBox(layout)
        return SkipUI.LayoutContainer(bridgedContent: content.Java_viewOrEmpty) { pass, width, height in
            let subviews = LayoutSubviews(pass: LayoutSubviewsPass(pass))
            let proposal = ProposedViewSize(width: width.isNaN ? nil : CGFloat(width), height: height.isNaN ? nil : CGFloat(height))
            var cache = layout.wrappedValue.makeCache(subviews: subviews)
            let size = layout.wrappedValue.sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
            layout.wrappedValue.placeSubviews(in: CGRect(origin: .zero, size: size), proposal: proposal, subviews: subviews, cache: &cache)
            subviews.pass.placeUnplaced(in: size, proposal: proposal)
            return subviews.pass.packed(size)
        }
    }
}

final class LayoutSubviewsPass {
    private let support: SkipUI.LayoutPass
    private let density: Double
    private var sizes: [[(proposal: ProposedViewSize, size: CGSize)]]
    private var values: [[ObjectIdentifier: Any]]
    private var isPlaced: [Bool]

    init(_ support: SkipUI.LayoutPass) {
        self.support = support
        self.density = support.density
        let count = support.count
        self.sizes = Array(repeating: [], count: count)
        self.values = Array(repeating: [:], count: count)
        self.isPlaced = Array(repeating: false, count: count)
    }

    var count: Int {
        return isPlaced.count
    }

    func value<K>(at index: Int, for key: K.Type) -> K.Value where K : LayoutValueKey {
        let id = ObjectIdentifier(key)
        if let value = values[index][id] {
            return value as! K.Value
        }
        let holder = support.layoutValueHolder(index: index, key: id.bridgedKey)
        let box: Box<K.Value>? = holder == SwiftObjectNil ? nil : holder.pointee()
        let value = box.map { $0.value } ?? K.defaultValue
        values[index][id] = value
        return value
    }

    func sizeThatFits(_ proposal: ProposedViewSize, at index: Int) -> CGSize {
        if let known = sizes[index].first(where: { $0.proposal == proposal }) {
            return known.size
        }
        let packed = support.sizeThatFits(index: index, width: Double(proposal.width ?? CGFloat.nan), height: Double(proposal.height ?? CGFloat.nan))
        let size = CGSize(width: Double(packed >> 32) / density, height: Double(packed & 0xFFFF_FFFF) / density)
        sizes[index].append((proposal, size))
        return size
    }

    func place(at index: Int, position: CGPoint, anchor: UnitPoint, proposal: ProposedViewSize) {
        isPlaced[index] = true
        var origin = position
        if anchor != .topLeading {
            let size = sizeThatFits(proposal, at: index)
            origin.x -= size.width * anchor.x
            origin.y -= size.height * anchor.y
        }
        support.place(index: index, x: Double(origin.x), y: Double(origin.y), width: Double(proposal.width ?? CGFloat.nan), height: Double(proposal.height ?? CGFloat.nan))
    }

    /// SwiftUI centers the subviews a layout leaves unplaced.
    func placeUnplaced(in size: CGSize, proposal: ProposedViewSize) {
        for index in isPlaced.indices where !isPlaced[index] {
            place(at: index, position: CGPoint(x: size.width / 2, y: size.height / 2), anchor: .center, proposal: proposal)
        }
    }

    func packed(_ size: CGSize) -> Int64 {
        func pixels(_ value: CGFloat) -> Int64 {
            let largestComposeSize = Double(0xFF_FFFF)
            return value.isFinite ? Int64(min(max(0, Double(value) * density), largestComposeSize).rounded()) : 0
        }
        return pixels(size.width) << 32 | pixels(size.height)
    }
}

public struct LayoutSubviews : Equatable, RandomAccessCollection, @unchecked Sendable {
    public typealias Element = LayoutSubview
    public typealias Index = Int

    let pass: LayoutSubviewsPass

    public var startIndex: Int {
        return 0
    }

    public var endIndex: Int {
        return pass.count
    }

    public subscript(index: Int) -> LayoutSubview {
        return LayoutSubview(pass: pass, index: index)
    }

    public static func ==(lhs: LayoutSubviews, rhs: LayoutSubviews) -> Bool {
        return lhs.pass === rhs.pass
    }
}

public struct LayoutSubview : Equatable {
    let pass: LayoutSubviewsPass
    let index: Int

    public subscript<K>(key: K.Type) -> K.Value where K : LayoutValueKey {
        return pass.value(at: index, for: key)
    }

    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
        return pass.sizeThatFits(proposal, at: index)
    }

    public func dimensions(in proposal: ProposedViewSize) -> ViewDimensions {
        let size = sizeThatFits(proposal)
        return ViewDimensions(width: size.width, height: size.height, separatorLeading: nil, separatorTrailing: nil)
    }

    public func place(at position: CGPoint, anchor: UnitPoint = .topLeading, proposal: ProposedViewSize) {
        pass.place(at: index, position: position, anchor: anchor, proposal: proposal)
    }

    public static func ==(lhs: LayoutSubview, rhs: LayoutSubview) -> Bool {
        return lhs.pass === rhs.pass && lhs.index == rhs.index
    }
}

public protocol LayoutValueKey {
    associatedtype Value
    static var defaultValue: Self.Value { get }
}

private extension ObjectIdentifier {
    var bridgedKey: Int64 {
        return Int64(Int(bitPattern: self))
    }
}

extension View {
    nonisolated public func layoutValue<K>(key: K.Type, value: K.Value) -> some View where K : LayoutValueKey {
        return ModifierView(target: self) {
            let ptr = SwiftObjectPointer.pointer(to: Box(value), retain: true)
            return $0.Java_viewOrEmpty.layoutValue(bridgedKey: ObjectIdentifier(key).bridgedKey, value: EnvironmentSupport(valueHolder: ptr))
        }
    }
}
