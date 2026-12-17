import SwiftUI

struct MenuView: View {
    @ObservedObject var state: AppState
    @State private var cityDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let status = state.status {
                Label(status, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Divider()

            Picker("Weather", selection: $state.override) {
                Text("Live weather").tag(WeatherCondition?.none)
                Divider()
                ForEach(WeatherCondition.allCases) { condition in
                    Label(condition.label, systemImage: condition.symbol(isDay: state.isDay))
                        .tag(WeatherCondition?.some(condition))
                }
            }

            Picker("Time of day", selection: $state.phaseOverride) {
                Text("Live (\(state.livePhase.label.lowercased()))").tag(DayPhase?.none)
                Divider()
                ForEach(DayPhase.allCases) { phase in
                    Text(phase.label).tag(DayPhase?.some(phase))
                }
            }

            Divider()

            sectionTitle("Theme")
            Toggle("Weather wallpaper", isOn: $state.themeWallpaper)
            Toggle("Dark mode at night and in storms", isOn: $state.themeDarkMode)
            Toggle("Accent colour (experimental)", isOn: $state.themeAccent)
            if let notice = state.themeNotice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Your original look comes back when you turn these off or quit.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Divider()

            sectionTitle("Effects")
            Toggle("Ambient sound", isOn: $state.soundEnabled)
            HStack {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: $state.volume, in: 0...1)
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
            }
            .disabled(!state.soundEnabled)

            Toggle("Pause effects", isOn: $state.paused)
            Toggle("Pause on battery or Low Power Mode", isOn: $state.pauseOnBattery)
            if state.isThrottledByPower && !state.paused {
                Text("Paused to save battery.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                sectionTitle("City")
                HStack {
                    TextField("Leave blank to use your location", text: $cityDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { state.setCity(cityDraft) }
                    Button("Set") { state.setCity(cityDraft) }
                }
            }

            Divider()

            HStack {
                Button {
                    Task { await state.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(state.isRefreshing)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { cityDraft = state.manualCity }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: state.effectiveCondition.symbol(isDay: state.isDay))
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 28))
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.effectiveCondition.label).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if let temperature = state.snapshot?.temperature {
                Text("\(Int(temperature.rounded()))°").font(.title2.weight(.medium))
            }
        }
    }

    private var subtitle: String {
        if state.override != nil || state.phaseOverride != nil {
            let live = state.snapshot?.condition.label.lowercased() ?? "unknown"
            return "Preview — live is \(live), \(state.livePhase.label.lowercased())"
        }
        var parts: [String] = []
        if !state.locationName.isEmpty { parts.append(state.locationName) }
        if let updated = state.lastUpdated {
            parts.append("updated \(updated.formatted(date: .omitted, time: .shortened))")
        }
        return parts.isEmpty ? "Seeb Flows With Weather" : parts.joined(separator: " · ")
    }
}
