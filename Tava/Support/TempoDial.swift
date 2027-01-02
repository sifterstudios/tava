import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The tempo control: a ring of ticks around the number, with minus and plus beside it.
/// Turn the ring, tap or hold a button, or tap the number and type it.
///
/// Where the screen is about the tempo it is the whole ring. Where the tempo shares a
/// phone screen with a clock, `isArc` shows the top of the same ring, so the beats and the
/// click's button stay in sight under it. It turns the same way.
///
/// The number follows the hand at once. `onChange` gets a tempo when it comes to rest, so
/// the click is scheduled afresh once for a turn and not once for every tempo passed.
struct TempoDial: View {
    let bpm: Int
    var isArc = false
    let onChange: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Metronome.self) private var metronome
    @State private var settle = TempoSettle()
    @State private var turn: TempoTurn?
    @GestureState private var isTurning = false
    /// The last tempo passed by hand. Each new one is felt on iPhone.
    @State private var felt = 0
    /// What has been typed so far, while the number is being typed.
    @State private var typed: String?
    @FocusState private var focus: Focus?
    #if os(macOS)
    @State private var isHovered = false
    @State private var scroll = TempoScroll()
    #endif

    private enum Focus { case dial, field }

    /// The tempo on show: the one still moving, or the one that is set.
    private var shown: Int { settle.pending ?? bpm }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(diameter: 248)
            row(diameter: 216)
            row(diameter: 184)
        }
        .onChange(of: isTurning) { _, active in
            // A ScrollView can cancel the drag without an onEnded callback.
            if !active { turn = nil }
        }
        .onDisappear { settle.finish() }
    }

    private func row(diameter: CGFloat) -> some View {
        HStack(spacing: Metric.medium) {
            if typed == nil {
                TempoStepButton(symbol: "minus", name: "Slower") { tap(up: false) } onHold: { hold(up: false) } onRelease: { settle.finish() }
            } else {
                sideButton("xmark", "Cancel") { typed = nil }
            }
            face(diameter)
            if let typed {
                sideButton("checkmark", "Set tempo") { set(typed) }
            } else {
                TempoStepButton(symbol: "plus", name: "Faster") { tap(up: true) } onHold: { hold(up: true) } onRelease: { settle.finish() }
            }
        }
    }

    private func sideButton(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .frame(width: TempoStepButton.side, height: TempoStepButton.side)
        }
        .buttonStyle(.actionIcon)
        .accessibilityLabel(name)
    }

    // MARK: The dial

    private func face(_ diameter: CGFloat) -> some View {
        ZStack {
            TempoScale(position: Double(shown), isFocused: focus == .dial)
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: shown)
                .frame(width: diameter, height: diameter)
            centre(diameter)
                .offset(y: isArc ? -diameter * 0.12 : 0)
        }
        .frame(width: diameter, height: isArc ? diameter * 0.62 : diameter, alignment: .top)
        .clipped()
        .contentShape(.rect)
        .gesture(turning(diameter), isEnabled: typed == nil)
        .focusable(typed == nil, interactions: .edit)
        .focused($focus, equals: .dial)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .rightArrow, .downArrow, .leftArrow], phases: [.down, .repeat]) { press in
            guard typed == nil else { return .ignored }
            let up = press.key == .upArrow || press.key == .rightArrow
            let next = press.modifiers.contains(.shift) ? TempoStep.held(shown, up: up) : TempoStep.tapped(shown, up: up)
            move(to: next)
            return .handled
        }
        .onKeyPress(characters: .decimalDigits) { press in
            guard typed == nil else { return .ignored }
            type(press.characters)
            return .handled
        }
        #if os(iOS)
        .sensoryFeedback(trigger: felt) { _, new in
            new.isMultiple(of: 10) ? .impact(weight: .medium) : .selection
        }
        #else
        .onHover { isHovered = $0 }
        .background {
            ScrollWatcher(isOn: isHovered && typed == nil) { delta, precise in
                let steps = scroll.steps(for: delta, precise: precise)
                if steps != 0 { move(to: Metronome.clamp(shown + steps)) }
            }
        }
        #endif
        .accessibilityElement(children: typed == nil ? .ignore : .contain)
        .accessibilityLabel("Tempo")
        .accessibilityValue("\(shown) beats per minute")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: tap(up: true)
            case .decrement: tap(up: false)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Up to the next ten") { set(TempoStep.held(shown, up: true)) }
        .accessibilityAction(named: "Down to the next ten") { set(TempoStep.held(shown, up: false)) }
        .accessibilityAction(named: "Type the tempo") { type("") }
    }

    @ViewBuilder
    private func centre(_ diameter: CGFloat) -> some View {
        if let typed {
            TextField("Tempo", text: Binding(get: { typed }, set: { text in
                // A field that is closing still reports its text. That must not reopen it.
                if self.typed != nil { self.typed = TempoEntry.digits(text) }
            }), prompt: Text("\(bpm)").foregroundStyle(Color.tavaMark))
                .font(.figure(64))
                .fontDesign(.monospaced)
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .focused($focus, equals: .field)
                .onSubmit { set(typed) }
                .onKeyPress(.escape) {
                    self.typed = nil
                    return .handled
                }
                .frame(width: diameter * 0.6)
                .accessibilityLabel("Tempo in beats per minute")
        } else {
            Button {
                type("")
            } label: {
                VStack(spacing: 0) {
                    Text("\(shown)")
                        .font(.figure(64))
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(shown)))
                        .animation(reduceMotion ? nil : .snappy, value: shown)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    // The figure is a fixed size, so its unit stops growing where it would
                    // push the figure out of the ring.
                    Text("BPM")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.tavaSecondary)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                .frame(width: diameter * 0.6, height: diameter * 0.5)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func turning(_ diameter: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($isTurning) { _, active, _ in active = true }
            .onChanged { value in
                let centre = CGPoint(x: diameter / 2, y: diameter / 2)
                let minimum = diameter / 2 * TempoTurn.deadZone
                let angle = TempoTurn.angle(of: value.location, around: centre)
                // The first sample already includes the gesture's minimum distance.
                let start = value.startLocation
                let outside = hypot(start.x - centre.x, start.y - centre.y) > minimum
                let initial = outside ? TempoTurn.angle(of: start, around: centre) : angle
                var turning = turn ?? TempoTurn(from: shown, at: initial)
                if turn == nil { focus = .dial }
                guard hypot(value.location.x - centre.x, value.location.y - centre.y) > minimum else {
                    turning.skipCentre()
                    turn = turning
                    return
                }
                let next = turning.move(to: angle)
                turn = turning
                move(to: next)
            }
            .onEnded { _ in
                turn = nil
                settle.finish()
            }
    }

    // MARK: Changes

    /// A tempo on its way somewhere: shown and felt now, handed on when it rests.
    private func move(to next: Int) {
        guard next != shown else { return }
        felt = next
        metronome.trackDial(settle)
        settle.propose(next, commit: onChange)
    }

    private func tap(up: Bool) {
        set(TempoStep.tapped(shown, up: up))
    }

    /// One jump of a held button. The click takes the tempo when the button is let go.
    private func hold(up: Bool) {
        let next = TempoStep.held(shown, up: up)
        guard next != shown else { return }
        felt = next
        metronome.trackDial(settle)
        settle.propose(next, rest: nil, commit: onChange)
    }

    private func set(_ next: Int) {
        settle.cancel()
        if next != bpm || metronome.trainer != nil { onChange(next) }
    }

    private func set(_ text: String) {
        typed = nil
        focus = .dial
        if let next = TempoEntry.bpm(from: text) { set(next) }
    }

    private func type(_ text: String) {
        settle.finish()
        typed = TempoEntry.digits(text)
        focus = .field
    }
}

/// The scale of the dial: one tick to a BPM, a longer one at each ten, turning under a
/// fixed index at the top. It ends where the tempo range ends.
private struct TempoScale: View, Animatable {
    /// The tempo under the index. A fraction while it slides from one to the next.
    var position: Double
    var isFocused = false

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            func point(_ angle: Double, _ distance: CGFloat) -> CGPoint {
                CGPoint(x: centre.x + cos(angle) * distance, y: centre.y + sin(angle) * distance)
            }
            let top = -Double.pi / 2
            let rim = radius - 6
            // A full turn is 90 BPM, so these ninety are the whole ring.
            let nearest = Int(position.rounded())
            for value in (nearest - 44)...(nearest + 45) where Metronome.bpmRange.contains(value) {
                let angle = top + (Double(value) - position) * TempoTurn.degreesPerBPM * .pi / 180
                let isTen = value.isMultiple(of: 10)
                var tick = Path()
                tick.move(to: point(angle, rim - (isTen ? 16 : 8)))
                tick.addLine(to: point(angle, rim))
                context.stroke(
                    tick, with: .color(isTen ? .tavaInk : .tavaMark),
                    lineWidth: isTen ? Metric.line : Metric.hair)
            }
            var index = Path()
            index.move(to: point(top, rim - 26))
            index.addLine(to: point(top, radius))
            context.stroke(index, with: .color(.tavaInk), style: StrokeStyle(lineWidth: Metric.liveLine, lineCap: .round))
            if isFocused {
                let ring = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2).insetBy(dx: 0.5, dy: 0.5))
                context.stroke(ring, with: .color(.tavaMark), lineWidth: Metric.hair)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Minus or plus beside a tempo. A tap is one step. Held, it jumps on until let go.
struct TempoStepButton: View {
    static var side: CGFloat { Platform.height(56, mac: 36) }

    let symbol: String
    let name: String
    var side = TempoStepButton.side
    let onTap: () -> Void
    /// One jump of a hold. Called again for as long as the button is held.
    let onHold: () -> Void
    /// The hold ended.
    let onRelease: () -> Void

    @State private var holding: Task<Void, Never>?
    /// This press became a hold, so its release is not a tap.
    @State private var wasHeld = false
    /// True while a finger rests on the button. It falls back by itself when the press
    /// ends or is taken away, as when the page under it starts to scroll.
    @GestureState private var isPressed = false

    var body: some View {
        Button {
            if !wasHeld { onTap() }
        } label: {
            Image(systemName: symbol)
                .font(side > 50 ? .title2.weight(.semibold) : .body.weight(.semibold))
                .frame(width: side, height: side)
        }
        .buttonStyle(.actionIcon)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($isPressed) { value, pressed, _ in
                    // A finger that wanders off is scrolling or leaving, not holding.
                    pressed = abs(value.translation.width) < side && abs(value.translation.height) < side
                }
        )
        .onChange(of: isPressed) { _, pressed in
            holding?.cancel()
            holding = nil
            if pressed {
                wasHeld = false
                holding = Task {
                    try? await Task.sleep(for: TempoStep.holdDelay)
                    while !Task.isCancelled {
                        wasHeld = true
                        onHold()
                        try? await Task.sleep(for: TempoStep.holdInterval)
                    }
                }
            } else if wasHeld {
                onRelease()
            }
        }
        .onDisappear {
            holding?.cancel()
            holding = nil
            if wasHeld { onRelease() }
        }
        .accessibilityLabel(name)
        // VoiceOver activation has no drag to reset the previous hold.
        .accessibilityAction { onTap() }
    }
}

#if os(macOS)
/// Reads the scroll wheel and the trackpad while the pointer is over a control, and keeps
/// the page under it from scrolling.
private struct ScrollWatcher: NSViewRepresentable {
    let isOn: Bool
    /// Travel since the last event, positive for up as the hand moved, and whether it is
    /// in points (a trackpad) or notches (a wheel).
    let onScroll: (Double, Bool) -> Void

    final class Watch: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        var monitor: Any?
        var onScroll: (Double, Bool) -> Void = { _, _ in }

        func set(_ on: Bool) {
            if on, monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                    guard let self, let window, event.window === window,
                        visibleRect.contains(convert(event.locationInWindow, from: nil))
                    else { return event }
                    // Neither the dial nor the page should coast after the fingers lift.
                    guard event.momentumPhase.isEmpty else { return nil }
                    let delta = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
                    self.onScroll(delta, event.hasPreciseScrollingDeltas)
                    return nil
                }
            } else if !on, let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        isolated deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }

    func makeNSView(context: Context) -> Watch { Watch(frame: .zero) }

    func updateNSView(_ watch: Watch, context: Context) {
        watch.onScroll = onScroll
        watch.set(isOn)
    }

    static func dismantleNSView(_ watch: Watch, coordinator: ()) {
        watch.set(false)
    }
}
#endif
