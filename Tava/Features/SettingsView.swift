import SwiftData
import SwiftUI
import WeatherKit

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.localJournalOnly) private var localOnly
    @Environment(Metronome.self) private var metronome
    @Environment(AppModel.self) private var app
    @AppStorage("dailyGoalMinutes") private var goalMinutes = 60
    @AppStorage("autoWeather") private var autoWeather = false
    @AppStorage("autoSleep") private var autoSleep = false
    @Environment(SleepProvider.self) private var sleepProvider
    @AppStorage("reminderOn") private var reminderOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 17 * 60
    @State private var exportURL: URL?
    @State private var exportFailed = false
    @State private var reminderDenied = false
    @State private var weatherLegalURL: URL?

    var body: some View {
        #if os(macOS)
        // The Settings window: the system's column form, as tall as what it holds.
        form
        #else
        // A screen pushed from Today: back takes you out, nothing needs confirming.
        form
            .navigationTitle("Settings")
            .inlineTitle()
        #endif
    }

    private var form: some View {
            SettingsForm {
                Section {
                    StepperField(
                        title: "Daily goal", text: Format.duration(TimeInterval(goalMinutes * 60)),
                        value: $goalMinutes, range: 5...600, step: 5)
                }

                Section {
                    Toggle("Daily reminder", isOn: $reminderOn)
                    if reminderOn {
                        DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    if reminderDenied {
                        Text("Notifications are turned off for Tava. Allow them in the Settings app to get the reminder.")
                            .font(.footnote)
                            .foregroundStyle(Color.tavaSecondary)
                    }
                }

                TitledSection("Metronome") {
                    Picker("Sound", selection: Binding(get: { metronome.sound }, set: { metronome.setSound($0) })) {
                        ForEach(ClickSound.allCases) { Text($0.title).tag($0) }
                    }
                }

                if Listener.isAvailable { HeadphonesSection() }

                Section {
                    Toggle("Fill in the weather automatically", isOn: $autoWeather)
                } header: {
                    Text("Weather")
                        .formHeading()
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Uses your location once a day, when you open Tava, to add the weather to your check-in. Your location is not stored.")
                            #if os(macOS)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            #endif
                        if let weatherLegalURL {
                            Link("Weather data from \u{F8FF} Weather. Data sources", destination: weatherLegalURL)
                                .foregroundStyle(Color.tavaInk)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
                }

                if SleepProvider.isAvailable {
                    Section {
                        Toggle("Read sleep from Health", isOn: $autoSleep)
                            .onChange(of: autoSleep) {
                                guard autoSleep else { return }
                                Task { await sleepProvider.refresh(askFirst: true) }
                            }
                    } header: {
                        Text("Sleep")
                            .formHeading()
                    } footer: {
                        Text("Adds how long you slept to each day, so Insights can show whether sleep changes how you play. Tava reads nothing else from Health and writes nothing to it. Your sleep stays on this device and is not synced to iCloud.")
                            .font(.footnote)
                            .foregroundStyle(Color.tavaSecondary)
                    }
                }

                Section {
                    if let exportURL {
                        ShareLink("Share export", item: exportURL)
                            .foregroundStyle(Color.tavaInk)
                    } else {
                        Button("Export all data") { export() }
                            .secondaryAction()
                            .foregroundStyle(Color.tavaInk)
                    }
                } header: {
                    Text("Your data")
                        .formHeading()
                } footer: {
                    Group {
                        if exportFailed {
                            Text("The export couldn't be written. Try again.")
                        } else {
                            Text(localOnly
                                ? "iCloud sync is unavailable. Export a copy of your journal for safekeeping."
                                : "Your journal is stored on this device and syncs when iCloud is available. The export is a JSON file with every exercise, practice entry and check-in.")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Color.tavaSecondary)
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
            }
            // A row that a switch or a button brings in makes room for itself.
            .motion(.unfold, value: reminderOn)
            .motion(.unfold, value: reminderDenied)
            .motion(.unfold, value: exportURL)
            .motion(.unfold, value: exportFailed)
            .onChange(of: reminderOn) { _, _ in updateReminder() }
            .onChange(of: reminderMinutes) { _, _ in updateReminder() }
            .task {
                weatherLegalURL = try? await WeatherService.shared.attribution.legalPageURL
            }
    }

    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: .now) ?? .now
            },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                reminderMinutes = (parts.hour ?? 17) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func updateReminder() {
        guard reminderOn else {
            Reminder.cancel()
            return
        }
        Task {
            let allowed = await Reminder.schedule(hour: reminderMinutes / 60, minute: reminderMinutes % 60)
            reminderDenied = !allowed
            if !allowed {
                reminderOn = false
            }
        }
    }

    private func export() {
        do {
            exportURL = try JournalExport(context: context, sleep: sleepProvider.nights, coach: app.memory.answers).write()
            exportFailed = false
        } catch {
            exportFailed = true
        }
    }
}

/// The headphones Tava has learned, and a way to measure the pair in use. Every pair plays
/// the click late by an amount of its own, and that decides what counts as on the beat.
private struct HeadphonesSection: View {
    @Environment(Metronome.self) private var metronome
    @Environment(Listener.self) private var listener
    @Query(PracticeStore.activeSessions) private var activeSessions: [PracticeSession]
    @State private var known = Calibration.known()

    var body: some View {
        Section {
            ForEach(known) { pair in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pair.name)
                        Text(pair.isMeasured ? "Measured from the click" : "Measured by playing along")
                            .font(.caption)
                            .foregroundStyle(Color.tavaSecondary)
                    }
                    Spacer()
                    Text("\(Int(pair.delayMs.rounded())) ms")
                        .font(.system(.body, design: .monospaced))
                    Button {
                        Calibration.clear(route: pair.route)
                        listener.refreshCalibration()
                        withMotion(.unfold) { known = Calibration.known() }
                    } label: {
                        Image(systemName: "xmark")
                            .frame(width: Platform.minimumTarget, height: Platform.minimumTarget)
                    }
                    .buttonStyle(.actionIcon)
                    .accessibilityLabel("Forget \(pair.name)")
                }
            }
            if listener.isCalibrating {
                HStack(spacing: Metric.medium) {
                    LineMeter(value: Double(listener.hitCount) / Double(Calibration.touchHitsNeeded), color: .tavaLive)
                    Button("Stop") { listener.stop() }
                }
                .frame(minHeight: Platform.minimumTarget)
            } else {
                Button("Measure these headphones", systemImage: "headphones") {
                    Task {
                        await listener.measureHeadphones(with: metronome)
                        withMotion(.unfold) { known = Calibration.known() }
                    }
                }
                // The click belongs to the session while one is running.
                .disabled(!activeSessions.isEmpty)
            }
        } header: {
            Text("Headphones").formHeading()
        } footer: {
            Text(note)
                .font(.footnote)
                .foregroundStyle(listener.calibrationSucceeded == false ? Color.tavaLive : Color.tavaSecondary)
        }
        .motion(.unfold, value: listener.isCalibrating)
        .tavaFeedback(trigger: listener.calibrationSucceeded) { _, succeeded in
            succeeded.map { $0 ? .success : .error }
        }
        .onDisappear { if listener.isCalibrating { listener.stop() } }
    }

    private var note: String {
        if listener.isCalibrating { return "Keep it still against the microphone until the line is full." }
        if let problem = listener.problem { return ListenPanel.explanation(problem) }
        switch listener.calibrationSucceeded {
        case true?: return "Learned. Tava uses this whenever these headphones are connected."
        case false?: return "The click wasn’t clear enough. Turn it up, find a quiet room and hold one side right against the microphone."
        case nil: return "Every pair plays the click a little late. Hold one side against the microphone at the bottom of the phone and Tava measures by how much. It takes a few seconds and is done once for each pair."
        }
    }
}
