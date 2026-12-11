#if canImport(SwiftUI) && canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)
import CoreGraphics
import Foundation
import OMC
import SwiftUI

/// A page of a chapter, rendered off the main actor and shown at its aspect ratio.
///
/// ```swift
/// OMCPageView(renderer: renderer, pageIndex: 3, options: RenderOptions(track: "en"))
///     .onBubbleTap { bubble in print(bubble.id) }
///     .onNoteTap { bubble, note in selectedNote = note }
/// ```
///
/// The page is rendered at the view's size times the display scale (`options.scale` is
/// replaced). With a note handler, bubbles that have a translator's note for the track get a
/// small round marker at their top-right corner, like the desktop reader; tapping it calls
/// the handler. Taps elsewhere call the bubble handler with the topmost bubble under the
/// finger (spec §2.5 hit testing), or nil.
@available(iOS 15.0, macOS 12.0, *)
public struct OMCPageView: View {
    private let renderer: OMCRenderer
    private let pageIndex: Int
    private let options: RenderOptions
    private var bubbleTap: (@MainActor (OMCBubble?) -> Void)?
    private var noteTap: (@MainActor (OMCBubble, String) -> Void)?
    private var rendered: (@MainActor (RenderResult) -> Void)?
    private var refresh: AnyHashable?

    @Environment(\.displayScale) private var displayScale
    @State private var page: RenderedPageBox?
    @State private var failure: String?

    /// A view of page `pageIndex` drawn by `renderer` with `options` (its scale is ignored).
    public init(renderer: OMCRenderer, pageIndex: Int, options: RenderOptions) {
        self.renderer = renderer
        self.pageIndex = pageIndex
        self.options = options
    }

    /// Calls `action` with the bubble under a tap, or nil for a tap outside every bubble.
    public func onBubbleTap(_ action: @escaping @MainActor (OMCBubble?) -> Void) -> OMCPageView {
        var copy = self
        copy.bubbleTap = action
        return copy
    }

    /// Shows note markers and calls `action` with the bubble and its note when one is tapped.
    public func onNoteTap(_ action: @escaping @MainActor (OMCBubble, String) -> Void) -> OMCPageView {
        var copy = self
        copy.noteTap = action
        return copy
    }

    /// Calls `action` after each render, with the overflow list and the laid-out bubbles.
    public func onRender(_ action: @escaping @MainActor (RenderResult) -> Void) -> OMCPageView {
        var copy = self
        copy.rendered = action
        return copy
    }

    /// Renders again whenever `id` changes (options are compared too, except `transformText`).
    public func refreshID<ID: Hashable>(_ id: ID) -> OMCPageView {
        var copy = self
        copy.refresh = AnyHashable(id)
        return copy
    }

    private var manifestPage: OMCPage? {
        renderer.file.manifest.pages.indices.contains(pageIndex) ? renderer.file.manifest.pages[pageIndex] : nil
    }

    /// The page view.
    public var body: some View {
        let page = manifestPage
        let aspect = page.map { CGFloat($0.width / Swift.max($0.height, 1)) } ?? 1
        GeometryReader { geo in
            content(size: geo.size, page: page)
                .task(id: RenderKey(size: geo.size, scale: displayScale, pageIndex: pageIndex, options: options, refresh: refresh)) {
                    await render(size: geo.size)
                }
        }
        .aspectRatio(aspect, contentMode: .fit)
    }

    @ViewBuilder
    private func content(size: CGSize, page: OMCPage?) -> some View {
        ZStack(alignment: .topLeading) {
            if let rendered = self.page {
                Image(decorative: rendered.page.image, scale: rendered.pixelScale)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size.width, height: size.height)
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
                    .modifier(TapLocation { point in tapped(at: point, size: size) })
            } else if let failure {
                Text(failure).font(.footnote).foregroundColor(.secondary)
                    .frame(width: size.width, height: size.height)
            } else {
                Color(white: 0.95).frame(width: size.width, height: size.height)
            }
            if let page, let noteTap, let rendered = self.page {
                let k = size.width / CGFloat(Swift.max(page.width, 1))
                ForEach(rendered.page.result.bubbles.filter { $0.note != nil }, id: \.id) { rb in
                    if let bubble = page.bubbles.first(where: { $0.id == rb.id }), let note = rb.note {
                        let r = noteMarkerRect(bubble, pageWidth: page.width)
                        NoteMarker(eink: options.eink, diameter: CGFloat(r.w) * k) { noteTap(bubble, note) }
                            .position(x: CGFloat(r.x + r.w / 2) * k, y: CGFloat(r.y + r.h / 2) * k)
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    @MainActor
    private func tapped(at point: CGPoint, size: CGSize) {
        guard let page = manifestPage, let bubbleTap, size.width > 0 else { return }
        let k = Double(size.width) / Swift.max(page.width, 1)
        let p = toImageSpace(x: Double(point.x), y: Double(point.y), scale: k)
        bubbleTap(bubbleAt(page.bubbles, x: p.x, y: p.y))
    }

    @MainActor
    private func render(size: CGSize) async {
        guard let page = manifestPage, size.width > 0, size.height > 0 else { return }
        var opts = options
        let pixelScale = displayScale > 0 ? displayScale : 1
        opts.scale = Double(size.width * pixelScale) / Swift.max(page.width, 1)
        let renderer = self.renderer
        let index = pageIndex
        let job = Task.detached(priority: .userInitiated) { () -> Result<RenderedPage, Error> in
            Result { try renderer.render(pageIndex: index, options: opts) }
        }
        let outcome = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
        if Task.isCancelled { return }
        switch outcome {
        case .success(let rendered):
            self.page = RenderedPageBox(page: rendered, pixelScale: pixelScale)
            failure = nil
            self.rendered?(rendered.result)
        case .failure(let error):
            failure = (error as? OMCError)?.message ?? error.localizedDescription
        }
    }
}

private struct RenderedPageBox: @unchecked Sendable {
    let page: RenderedPage
    let pixelScale: CGFloat
}

private struct RenderKey: Equatable {
    let size: CGSize
    let scale: CGFloat
    let pageIndex: Int
    let options: RenderOptions
    let refresh: AnyHashable?

    static func == (a: RenderKey, b: RenderKey) -> Bool {
        a.size == b.size && a.scale == b.scale && a.pageIndex == b.pageIndex && a.refresh == b.refresh
            && a.options.track == b.options.track && a.options.ruby == b.options.ruby
            && a.options.blackAndWhite == b.options.blackAndWhite && a.options.eink == b.options.eink
            && a.options.furiganaLevel == b.options.furiganaLevel && a.options.sfxHalo == b.options.sfxHalo
    }
}

@available(iOS 15.0, macOS 12.0, *)
private struct NoteMarker: View {
    let eink: Bool
    let diameter: CGFloat
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(eink ? Color.white : Color.accentColor)
                if eink { Circle().stroke(Color.black, lineWidth: Swift.max(1, diameter * 0.08)) }
                Text("*")
                    .font(.system(size: diameter * 0.6, weight: .bold))
                    .foregroundColor(eink ? .black : .white)
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: eink ? .clear : Color.black.opacity(0.3), radius: diameter * 0.08)
            // A comfortable touch target even when the marker is small.
            .frame(width: Swift.max(diameter, 44), height: Swift.max(diameter, 44))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Translator's note"))
    }
}

/// Reports where a tap landed, in the view's coordinates.
@available(iOS 15.0, macOS 12.0, *)
private struct TapLocation: ViewModifier {
    let action: @MainActor (CGPoint) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            content.onTapGesture(coordinateSpace: .local) { action($0) }
        } else {
            content.gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onEnded { value in
                let d = hypot(value.translation.width, value.translation.height)
                if d < 10 { action(value.startLocation) }
            })
        }
    }
}

#if canImport(UIKit) && !os(watchOS)
import UIKit

/// A UIKit view controller showing one page (an ``OMCPageView`` in a hosting controller).
@available(iOS 15.0, *)
@MainActor
public final class OMCPageViewController: UIHostingController<OMCPageView> {
    /// A controller showing page `pageIndex`, calling the handlers for taps.
    public init(renderer: OMCRenderer, pageIndex: Int, options: RenderOptions,
                onBubbleTap: (@MainActor (OMCBubble?) -> Void)? = nil,
                onNoteTap: (@MainActor (OMCBubble, String) -> Void)? = nil) {
        var view = OMCPageView(renderer: renderer, pageIndex: pageIndex, options: options)
        if let onBubbleTap { view = view.onBubbleTap(onBubbleTap) }
        if let onNoteTap { view = view.onNoteTap(onNoteTap) }
        super.init(rootView: view)
    }

    @available(*, unavailable)
    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}
#endif
#endif
