import AppKit
import SwiftUI

/// The welcome that grows out of the notch on first launch.
final class WelcomeWindowController {
    static let shared = WelcomeWindowController()
    private var panel: NSPanel?

    func show() {
        guard panel == nil else {
            panel?.orderFrontRegardless()
            return
        }
        let size = CGSize(width: 460, height: 340)
        guard let screen = NSScreen.main else { return }
        let notch = NotchMetrics.measure(screen)
        let top = notch.hasNotch ? screen.frame.maxY : screen.visibleFrame.maxY

        let p = NSPanel(contentRect: NSRect(x: screen.frame.midX - size.width / 2,
                                            y: top - size.height,
                                            width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.appearance = NSAppearance(named: .darkAqua)
        p.contentView = NSHostingView(rootView: WelcomeView { [weak self] in
            self?.dismiss()
        })
        panel = p
        p.orderFrontRegardless()

        if Settings.shared.effectiveReduceMotion {
            return
        }

        // Grow down out of the notch.
        let end = p.frame
        var start = end
        start.origin.y = top
        start.size.height = 0
        p.setFrame(start, display: false)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.5
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.18, 1.0, 0.28, 1.0)
            p.animator().setFrame(end, display: true)
        }
    }

    func dismiss() {
        guard let panel else { return }
        if Settings.shared.effectiveReduceMotion {
            panel.orderOut(nil)
            self.panel = nil
            return
        }
        var end = panel.frame
        end.origin.y = panel.frame.maxY
        end.size.height = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.4
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(end, display: true)
        } completionHandler: {
            panel.orderOut(nil)
            self.panel = nil
        }
    }
}

struct WelcomeView: View {
    var onClose: () -> Void
    @State private var step = 0

    private let steps: [(String, String, String)] = [
        ("record.circle", "Welcome to Needle", "Your notch is now a record player. Hover it to peek at the song, click it to open the player."),
        ("music.note", "Play something", "Start a song in Spotify or Apple Music. Needle picks it up by itself — there is nothing to sign in to."),
        ("text.quote", "Words, on time", "The lyrics follow the song, word by word, on the lock screen or on your desktop."),
        ("desktopcomputer", "It is all yours", "Set the island, the lock screen, the desktop and the words your way in Settings.")
    ]

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(.white.opacity(0.16)).frame(width: 44, height: 4).padding(.top, 12)

            Spacer(minLength: 0)

            let s = steps[min(step, steps.count - 1)]
            VStack(spacing: 12) {
                Image(systemName: s.0)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: AppModel.shared.tint.opacity(0.8), radius: 18)
                Text(s.1)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(s.2)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .transition(.opacity)

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                ForEach(0..<steps.count, id: \.self) { i in
                    Circle()
                        .fill(.white.opacity(i == step ? 0.85 : 0.2))
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.bottom, 16)

            HStack(spacing: 10) {
                if step > 0 {
                    Button("Back") { step -= 1 }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                Button(step == steps.count - 1 ? "Get Started" : "Next") {
                    if step == steps.count - 1 { onClose() } else { step += 1 }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(Capsule().fill(.white))
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 22)
        }
        .frame(width: 460, height: 340)
        .background(
            ZStack {
                IslandShape(topRadius: 0, bottomRadius: 34)
                    .fill(Color.black)
                IslandShape(topRadius: 0, bottomRadius: 34)
                    .fill(LinearGradient(colors: [AppModel.shared.tint.opacity(0.35), .clear],
                                         startPoint: .top, endPoint: .center))
            }
        )
    }
}
