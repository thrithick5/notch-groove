import AppKit
import SwiftUI

/// A small floating cover that follows the pointer while the album cover is
/// dragged out of the island, so the art visibly travels from the notch to
/// wherever it is dropped on the desktop.
final class CoverDragController {
    static let shared = CoverDragController()
    private let state = DragCoverState()
    private var window: NSPanel?
    private var visible = false

    func update(image: NSImage?, at point: NSPoint, progress: CGFloat) {
        let t = min(max(progress, 0), 1)
        let side = 58 + 96 * t
        state.image = image
        state.tint = AppModel.shared.tint
        state.side = side

        buildIfNeeded()
        guard let window else { return }
        window.setFrame(NSRect(x: point.x - side / 2, y: point.y - side / 2,
                               width: side, height: side),
                        display: true)
        if !visible {
            window.alphaValue = 1
            window.orderFrontRegardless()
            visible = true
        }
    }

    func drop(at point: NSPoint) {
        finish()
    }

    func cancel() {
        finish()
    }

    private func finish() {
        guard let window, visible else { return }
        visible = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 0
        } completionHandler: {
            window.orderOut(nil)
            window.alphaValue = 1
        }
    }

    private func buildIfNeeded() {
        guard window == nil else { return }
        let w = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 120, height: 120),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        // Above every window while the drag is in flight, then it disappears.
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 3)
        w.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        w.isReleasedWhenClosed = false

        let host = NSHostingView(rootView: DragCoverView(state: state))
        host.autoresizingMask = [.width, .height]
        w.contentView = host
        window = w
    }
}

final class DragCoverState: ObservableObject {
    @Published var image: NSImage?
    @Published var tint: Color = .white
    @Published var side: CGFloat = 120
}

struct DragCoverView: View {
    @ObservedObject var state: DragCoverState

    var body: some View {
        ArtworkView(image: state.image, tint: state.tint)
            .frame(width: state.side, height: state.side)
            .clipShape(RoundedRectangle(cornerRadius: state.side * 0.09, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: state.side * 0.09, style: .continuous)
                    .stroke(.white.opacity(0.2), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 18, y: 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
    }
}
