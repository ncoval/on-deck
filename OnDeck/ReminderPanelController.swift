//
//  ReminderPanelController.swift
//  On Deck
//
//  The AppKit side of a reminder card. SwiftUI draws the card (ReminderView.swift); this
//  file puts it in a borderless, non-activating floating panel that sits above full-screen
//  apps, appears on every Space, takes clicks without stealing keyboard focus from what
//  you're doing, and animates in, between stack slots, and out.
//

import AppKit
import SwiftUI

/// A borderless floating panel that never steals focus but still takes clicks.
final class ReminderPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Lets the first click on a button work even when On Deck isn't the active app.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Per-card state shared by the panel controller and the SwiftUI view.
final class ReminderViewModel: ObservableObject {
    @Published var meeting: Meeting
    @Published var showDetails = false
    @Published var snoozeChoice: SnoozeOption = .twoMinutes
    /// One-line summary when several cards are stacked and this isn't the top one.
    @Published var compact = false
    init(meeting: Meeting) { self.meeting = meeting }
}

/// Owns one reminder card: builds the window, drops it in from the top of the screen,
/// moves it when cards above it go away, and lifts it out when closed.
@MainActor
final class ReminderPanelController {
    // Layout constants for every card.
    static let width: CGFloat = 660
    static let topMargin: CGFloat = 14
    static let spacing: CGFloat = 12

    private let panel: ReminderPanel
    private let hosting: FirstMouseHostingView<AnyView>
    private let model: ReminderViewModel
    private var screen: NSScreen
    private var offset: CGFloat = 0
    /// A second, never-shown copy of the card used only to measure its height.
    /// (The live hosting view can report a height of 0 once its window is sized.)
    private let measurer: NSHostingView<AnyView>
    private var cardHeight: CGFloat = 200
    private var lastTarget: NSRect = .zero

    /// The card's intended height (not its mid-animation frame).
    var height: CGFloat { cardHeight }

    init(meeting: Meeting, engine: ReminderEngine) {
        model = ReminderViewModel(meeting: meeting)
        screen = NSScreen.main ?? NSScreen.screens[0]
        hosting = FirstMouseHostingView(rootView: AnyView(
            ReminderView(model: model).environmentObject(engine)
        ))
        hosting.sizingOptions = []
        measurer = NSHostingView(rootView: AnyView(
            ReminderView(model: model).environmentObject(engine)
        ))

        panel = ReminderPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.contentView = hosting

        panel.setContentSize(NSSize(width: Self.width, height: fittedHeight()))
    }

    /// Slowly drops the card in from above the top edge of the screen.
    func present(atOffset offset: CGFloat) {
        self.offset = offset
        screen = NSScreen.main ?? NSScreen.screens[0]
        let target = targetFrame()
        lastTarget = target
        var start = target
        start.origin.y = screen.frame.maxY + 20
        panel.setFrame(start, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 1.1
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 0.84, 0.24, 1.0)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        }, completionHandler: { [weak self] in
            self?.panel.invalidateShadow()
        })
    }

    /// Puts the card at its place in the stack. Does nothing if it's already headed there,
    /// so it's safe to call every second.
    func move(toOffset newOffset: CGFloat) {
        offset = newOffset
        let target = targetFrame()
        guard target != lastTarget else { return }
        lastTarget = target
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        }
    }

    /// Called every second. Returns true if the card's height changed (e.g. when it
    /// turns red and the alarm checkbox goes away); the engine then re-stacks the cards.
    func update(meeting: Meeting) -> Bool {
        if meeting != model.meeting { model.meeting = meeting }
        let old = cardHeight
        return abs(fittedHeight() - old) > 0.5
    }

    /// Used by the engine to order the stack newest-first.
    var meetingStart: Date { model.meeting.start }

    /// Re-reads the card's height after SwiftUI has had time to redraw.
    func remeasure() { _ = fittedHeight() }

    /// Switches between the full card and the one-line summary used lower in the stack.
    func setCompact(_ compact: Bool) {
        guard model.compact != compact else { return }
        model.compact = compact
        if compact { model.showDetails = false }
        // Re-measure right away; the engine then re-stacks every card.
        _ = fittedHeight()
    }

    /// Logged by the `--test-stack` self-test.
    var debugDescription: String {
        "compact=\(model.compact) offset=\(offset) frame=\(panel.frame) measured=\(cardHeight) visible=\(panel.isVisible) alpha=\(panel.alphaValue)"
    }

    /// Re-raises the card, e.g. after the screen is unlocked.
    func bringToFront() {
        panel.orderFrontRegardless()
    }

    /// Lifts the card up while fading it out, then closes the window.
    func dismissAnimated() {
        let panel = self.panel
        var end = panel.frame
        end.origin.y += 40
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(end, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
            panel.close()
        })
    }

    /// The card's natural SwiftUI height, measured on the hidden copy. Keeps the last good
    /// value if a measurement comes back implausibly small.
    private func fittedHeight() -> CGFloat {
        measurer.layoutSubtreeIfNeeded()
        var h = ceil(measurer.fittingSize.height)
        if h < 20 {
            hosting.layoutSubtreeIfNeeded()
            h = ceil(hosting.fittingSize.height)
        }
        if h >= 20 { cardHeight = h }
        return cardHeight
    }

    /// Centered at the top of the screen's visible area (below the menu bar), pushed
    /// down by `offset` for cards lower in the stack.
    private func targetFrame() -> NSRect {
        let visible = screen.visibleFrame
        let h = fittedHeight()
        return NSRect(x: visible.midX - Self.width / 2,
                      y: visible.maxY - Self.topMargin - offset - h,
                      width: Self.width,
                      height: h)
    }
}
