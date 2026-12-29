import SwiftUI

struct MetronomeView: View {
    @Environment(Metronome.self) private var metronome
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                BeatDots()
                BPMStepper(bpm: metronome.bpm) { metronome.setBPM($0) }
                Slider(
                    value: Binding(
                        get: { Double(metronome.bpm) },
                        set: { metronome.setBPM(Int($0.rounded())) }
                    ),
                    in: Double(Metronome.bpmRange.lowerBound)...Double(Metronome.bpmRange.upperBound)
                )
                .tint(.tavaViolet)
                .accessibilityLabel("Tempo")
                .accessibilityValue("\(metronome.bpm) beats per minute")

                HStack(spacing: 12) {
                    Button {
                        metronome.tapTempo()
                    } label: {
                        Label("Tap", systemImage: "hand.tap")
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glass)

                    Menu {
                        Picker("Beats per bar", selection: Binding(
                            get: { metronome.beatsPerBar },
                            set: { metronome.setBeatsPerBar($0) }
                        )) {
                            ForEach(1...9, id: \.self) { beats in
                                Text("\(beats) beats").tag(beats)
                            }
                        }
                    } label: {
                        Label("\(metronome.beatsPerBar) per bar", systemImage: "square.grid.3x1.below.line.grid.1x2")
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glass)
                }
                .font(.subheadline.weight(.semibold))
                .controlSize(.large)

                Button {
                    metronome.toggle()
                } label: {
                    Label(metronome.isPlaying ? "Stop" : "Start", systemImage: metronome.isPlaying ? "stop.fill" : "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .tint(.tavaViolet)
                .controlSize(.large)

                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle("Metronome")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// One dot per beat in the bar; the sounding beat lights up, read from the audio clock.
struct BeatDots: View {
    @Environment(Metronome.self) private var metronome

    var body: some View {
        TimelineView(.animation(paused: !metronome.isPlaying)) { _ in
            let current = metronome.currentBeat()
            HStack(spacing: 10) {
                ForEach(0..<metronome.beatsPerBar, id: \.self) { beat in
                    Circle()
                        .fill(beat == current ? Color.tavaViolet : Color.secondary.opacity(0.25))
                        .frame(width: beat == 0 ? 16 : 12, height: beat == 0 ? 16 : 12)
                        .scaleEffect(beat == current ? 1.3 : 1)
                }
            }
            .frame(height: 24)
        }
        .accessibilityHidden(true)
    }
}
