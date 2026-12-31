import SwiftData
import SwiftUI
import WeatherKit

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.localJournalOnly) private var localOnly
    @Environment(Metronome.self) private var metronome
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
        NavigationStack {
            form
                .navigationTitle("Settings")
                .inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .tavaTrailing) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        #endif
    }

    private var form: some View {
            EditorForm(width: 600) {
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
            exportURL = try JournalExport(context: context, sleep: sleepProvider.nights).write()
            exportFailed = false
        } catch {
            exportFailed = true
        }
    }
}
