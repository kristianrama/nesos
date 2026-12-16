import SwiftUI
import AppKit

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @Namespace private var ns

    var body: some View {
        let mode = model.mode
        let accent = model.nowPlaying.accent
        let shape = NotchShape(ear: model.ear, bottomRadius: model.bottomRadius)

        ZStack(alignment: .top) {
            shape.fill(Color.black)

            // Alone colorato preso dalla copertina, solo da espansa
            if mode == .expanded && model.nowPlaying.track != nil {
                RadialGradient(colors: [accent.opacity(0.32), accent.opacity(0)],
                               center: UnitPoint(x: 0.12, y: 0.85),
                               startRadius: 0, endRadius: 300)
                    .transition(.opacity)
            }

            Group {
                switch mode {
                case .idle:
                    Color.clear
                case .music:
                    CompactMusicView(model: model, ns: ns)
                case .charging:
                    CompactChargingView(battery: model.battery, height: model.notchSize.height)
                case .event:
                    CompactEventView(calendar: model.calendar, height: model.notchSize.height)
                case .device:
                    if let info = model.audio.banner {
                        DeviceBannerView(audio: model.audio, info: info, notchHeight: model.notchSize.height)
                    }
                case .expanded:
                    ExpandedView(model: model, ns: ns)
                }
            }
            .padding(.horizontal, model.ear)
            .id(mode)
            .transition(AnyTransition.asymmetric(
                insertion: AnyTransition(.blurReplace).combined(with: .scale(scale: 0.9, anchor: .top)),
                removal: AnyTransition(.blurReplace).combined(with: .opacity)))
        }
        .frame(width: model.size.width, height: model.size.height)
        .clipShape(shape)
        .background(
            shape.fill(Color.black)
                .shadow(color: .black.opacity(mode == .expanded ? 0.55 : 0), radius: 22, y: 10)
        )
        .animation(.spring(response: 0.45, dampingFraction: 0.74), value: mode)
        .animation(.easeInOut(duration: 0.6), value: accent)
        .contextMenu {
            Button(LoginItem.isEnabled ? "✓ Avvia al login" : "Avvia al login") { LoginItem.toggle() }
            Button("Richiedi accesso alla musica") { model.nowPlaying.requestAccessManually() }
            Button(model.proximity.enabled ? "✓ Animazione apertura custodia AirPods" : "Animazione apertura custodia AirPods") {
                model.proximity.setEnabled(!model.proximity.enabled)
            }
            Button("Prova animazione AirPods") { model.setHover(false); model.audio.simulate() }
            Button("Diagnostica…") { Diagnostics.show() }
            Divider()
            Button("Esci da Nesos") { NSApp.terminate(nil) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Forma

/// Rettangolo con angoli inferiori arrotondati e due "orecchie" concave in alto,
/// come il raccordo della Dynamic Island / del notch con la barra dei menu.
struct NotchShape: Shape {
    var ear: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, bottomRadius) }
        set { ear = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let e = max(0, ear)
        let br = max(0, min(bottomRadius, r.height - e, (r.width - 2 * e) / 2))

        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + e, y: r.minY + e),
                       control: CGPoint(x: r.minX + e, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + e, y: r.maxY - br))
        p.addQuadCurve(to: CGPoint(x: r.minX + e + br, y: r.maxY),
                       control: CGPoint(x: r.minX + e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - e - br, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - e, y: r.maxY - br),
                       control: CGPoint(x: r.maxX - e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - e, y: r.minY + e))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY),
                       control: CGPoint(x: r.maxX - e, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Stati compatti

struct CompactMusicView: View {
    @ObservedObject var model: IslandModel
    let ns: Namespace.ID

    var body: some View {
        HStack {
            ArtworkView(image: model.nowPlaying.artwork, size: 22, radius: 6)
                .matchedGeometryEffect(id: "artwork", in: ns)
            Spacer(minLength: 0)
            AudioBars(playing: model.nowPlaying.track?.isPlaying == true,
                      color: model.nowPlaying.accent)
                .matchedGeometryEffect(id: "bars", in: ns)
        }
        .padding(.horizontal, 10)
        .frame(height: model.notchSize.height)
    }
}

struct CompactChargingView: View {
    @ObservedObject var battery: BatteryService
    let height: CGFloat

    var body: some View {
        HStack {
            Image(systemName: "bolt.fill")
                .symbolEffect(.pulse, options: .repeating)
            Spacer(minLength: 0)
            Text("\(battery.level)%")
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(Color.green)
        .padding(.horizontal, 10)
        .frame(height: height)
    }
}

struct CompactEventView: View {
    @ObservedObject var calendar: CalendarService
    let height: CGFloat

    var body: some View {
        if let e = calendar.imminent {
            TimelineView(.periodic(from: .now, by: 15)) { ctx in
                let mins = max(0, Int((e.start.timeIntervalSince(ctx.date) / 60).rounded(.up)))
                HStack {
                    Image(systemName: "calendar")
                        .foregroundStyle(e.color)
                        .symbolEffect(.pulse, options: .repeating)
                    Spacer(minLength: 0)
                    Text("\(mins) min")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(Color.white)
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .padding(.horizontal, 10)
                .frame(height: height)
            }
        }
    }
}

// MARK: - AirPods / cuffie

struct DeviceBannerView: View {
    @ObservedObject var audio: AudioDeviceWatcher   // contiene lo stato dell'animazione (niente State locale)
    let info: HeadphonesInfo
    let notchHeight: CGFloat
    private var appeared: Bool { audio.revealed }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)
            HStack(spacing: 14) {
                Image(systemName: info.symbol)
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.75)],
                                                    startPoint: .top, endPoint: .bottom))
                    .frame(width: 48)
                    .rotation3DEffect(.degrees(appeared ? 0 : -80), axis: (x: 0, y: 1, z: 0))
                    .scaleEffect(appeared ? 1 : 0.3)
                    .opacity(appeared ? 1 : 0)
                    .symbolEffect(.bounce, value: appeared)

                VStack(alignment: .leading, spacing: 2) {
                    Text(info.name)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    Text(info.subtitle)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.5))
                }
                .offset(x: appeared ? 0 : -12)
                .opacity(appeared ? 1 : 0)

                Spacer(minLength: 8)

                HStack(spacing: 10) {
                    ForEach(info.levels) { level in
                        BatteryRing(level: level.value, label: level.id, filled: audio.ringsFilled)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.5, dampingFraction: 0.7), value: info.levels)
            }
            .padding(.horizontal, 22)
            .frame(maxHeight: .infinity)
        }
    }
}

struct BatteryRing: View {
    let level: Int
    let label: String
    let filled: Bool

    private var color: Color {
        level <= 20 ? .red : (level <= 40 ? .yellow : .green)
    }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(color.opacity(0.2), lineWidth: 3.5)
                Circle()
                    .trim(from: 0, to: filled ? CGFloat(level) / 100 : 0)
                    .stroke(color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: color.opacity(0.6), radius: 3)
                Text("\(level)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
            }
            .frame(width: 32, height: 32)
            Text(label)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.5))
        }
        .frame(width: 44)
    }
}

// MARK: - Stato espanso

struct ExpandedView: View {
    @ObservedObject var model: IslandModel
    let ns: Namespace.ID

    var body: some View {
        VStack(spacing: 10) {
            // Riga superiore: occupa la fascia ai lati del notch fisico
            HStack {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text(ctx.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .lineLimit(1)
                }
                Spacer(minLength: model.notchSize.width + 16)
                BatteryBadge(battery: model.battery)
            }
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(Color.white.opacity(0.7))
            .frame(height: model.notchSize.height)

            HStack(alignment: .center, spacing: 18) {
                Group {
                    if let track = model.nowPlaying.track {
                        NowPlayingCard(track: track,
                                       artwork: model.nowPlaying.artwork,
                                       accent: model.nowPlaying.accent,
                                       ns: ns,
                                       hover: model.hover) { cmd in
                            model.nowPlaying.send(cmd)
                        }
                    } else {
                        IdleCard(note: model.nowPlaying.permissionNote)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 1)
                    .padding(.vertical, 6)

                InfoColumn(weather: model.weather,
                           calendar: model.calendar,
                           accent: model.nowPlaying.track == nil ? .white : model.nowPlaying.accent)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 14)
    }
}

struct NowPlayingCard: View {
    let track: Track
    let artwork: NSImage?
    let accent: Color
    let ns: Namespace.ID
    let hover: HoverState
    let onCommand: (NowPlayingService.Command) -> Void

    var body: some View {
        HStack(spacing: 16) {
            ArtworkView(image: artwork, size: 92, radius: 16)
                .matchedGeometryEffect(id: "artwork", in: ns)
                .shadow(color: accent.opacity(0.45), radius: 14, y: 4)
                .scaleEffect(track.isPlaying ? 1 : 0.9)   // si "ritira" in pausa, come su iPhone
                .animation(.spring(response: 0.4, dampingFraction: 0.65), value: track.isPlaying)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.55))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    AudioBars(playing: track.isPlaying, color: accent)
                        .matchedGeometryEffect(id: "bars", in: ns)
                }

                ProgressRow(track: track, accent: accent)

                HStack(spacing: 26) {
                    ControlButton("backward.fill", id: "prev", hover: hover) { onCommand(.previous) }
                    ControlButton(track.isPlaying ? "pause.fill" : "play.fill", id: "play", size: 22, hover: hover) {
                        onCommand(.playPause)
                    }
                    ControlButton("forward.fill", id: "next", hover: hover) { onCommand(.next) }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct IdleCard: View {
    let note: String?

    var body: some View {
        HStack(alignment: .center, spacing: 22) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(ctx.date, format: .dateTime.hour().minute())
                    .font(.system(size: 50, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.65)],
                                                    startPoint: .top, endPoint: .bottom))
            }
            VStack(alignment: .leading, spacing: 8) {
                Label("Niente in riproduzione", systemImage: "music.note")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.5))
                Button {
                    NSWorkspace.shared.openApplication(
                        at: URL(fileURLWithPath: "/System/Applications/Music.app"),
                        configuration: NSWorkspace.OpenConfiguration(),
                        completionHandler: nil)
                } label: {
                    Label("Apri Musica", systemImage: "play.circle.fill")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScaleStyle())
                if let note {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.orange)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Meteo e calendario

struct InfoColumn: View {
    @ObservedObject var weather: WeatherService
    @ObservedObject var calendar: CalendarService
    let accent: Color

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(alignment: .leading, spacing: 10) {
                weatherRow
                WeekStrip(eventDays: calendar.eventDays, accent: accent, now: ctx.date)
                eventRow(now: ctx.date)
            }
        }
        .frame(width: 200)
    }

    @ViewBuilder private var weatherRow: some View {
        if let w = weather.current {
            HStack(spacing: 8) {
                Image(systemName: w.symbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 20))
                    .frame(width: 26)
                Text("\(Int(w.temperature.rounded()))°")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white)
                VStack(alignment: .leading, spacing: 0) {
                    Text(weather.place.isEmpty ? w.label : weather.place)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.85))
                    Text("\(w.label) · \(Int(w.low.rounded()))°/\(Int(w.high.rounded()))°")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.5))
                }
                .lineLimit(1)
            }
        } else {
            Label(weather.locationDenied ? "Posizione non consentita" : "Meteo in arrivo…",
                  systemImage: "cloud")
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.45))
                .frame(height: 28)
        }
    }

    @ViewBuilder private func eventRow(now: Date) -> some View {
        if !calendar.authorized {
            Text("Consenti l'accesso al Calendario in Privacy")
                .font(.system(size: 10, design: .rounded))
                .foregroundStyle(Color.orange)
        } else if let e = calendar.upcoming.first {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(e.color)
                    .frame(width: 3, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white)
                    Text(e.whenText(now: now))
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                .lineLimit(1)
            }
        } else {
            Label("Nessun evento in arrivo", systemImage: "checkmark.circle")
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.45))
        }
    }
}

struct WeekStrip: View {
    let eventDays: Set<Date>
    let accent: Color
    let now: Date

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let start = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let day = cal.date(byAdding: .day, value: i, to: start) ?? today
                let isToday = cal.isDate(day, inSameDayAs: today)
                VStack(spacing: 3) {
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.4))
                    Text(day.formatted(.dateTime.day()))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(isToday ? Color.black : Color.white.opacity(day < today ? 0.35 : 0.85))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(isToday ? accent : Color.clear))
                    Circle()
                        .fill(eventDays.contains(day) ? Color.white.opacity(0.55) : Color.clear)
                        .frame(width: 3, height: 3)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Componenti

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.06)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
        )
    }
}

struct AudioBars: View {
    let playing: Bool
    var color: Color = .white

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let k = Double(i)
                    let h = playing ? 0.3 + 0.7 * abs(sin(t * (3.1 + k * 0.85) + k * 1.3)) : 0.25
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: 14 * h)
                }
            }
            .frame(height: 14)
        }
    }
}

struct ProgressRow: View {
    let track: Track
    let accent: Color

    var body: some View {
        // Ridisegna 10 volte al secondo solo mentre suona: barra fluida, CPU trascurabile
        TimelineView(.animation(minimumInterval: 0.1, paused: !track.isPlaying)) { ctx in
            let pos = track.position(at: ctx.date)
            let frac = track.duration > 0 ? min(max(pos / track.duration, 0), 1) : 0
            HStack(spacing: 8) {
                Text(timeString(pos)).monospacedDigit()
                    .frame(width: 32, alignment: .leading)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(accent.opacity(0.22))
                        Capsule()
                            .fill(LinearGradient(colors: [accent.opacity(0.85), accent],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, g.size.width * frac))
                            .shadow(color: accent.opacity(0.6), radius: 4)
                    }
                }
                .frame(height: 4)
                Text("-" + timeString(max(0, track.duration - pos))).monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(Color.white.opacity(0.5))
        }
    }

    private func timeString(_ s: Double) -> String {
        let total = max(0, Int(s.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

final class HoverState: ObservableObject {
    @Published var id: String?
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let id: String
    @ObservedObject var hover: HoverState
    let action: () -> Void
    private var hovering: Bool { hover.id == id }

    init(_ symbol: String, id: String, size: CGFloat = 15, hover: HoverState, action: @escaping () -> Void) {
        self.symbol = symbol
        self.id = id
        self.size = size
        self.hover = hover
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Color.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 38, height: 34)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { inside in
            if inside { hover.id = id } else if hover.id == id { hover.id = nil }
        }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

struct BatteryBadge: View {
    @ObservedObject var battery: BatteryService

    var body: some View {
        if battery.hasBattery {
            HStack(spacing: 4) {
                Text("\(battery.level)%")
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Image(systemName: symbol)
                    .foregroundStyle(color)
            }
        }
    }

    private var symbol: String {
        if battery.isCharging { return "battery.100percent.bolt" }
        switch battery.level {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    private var color: Color {
        if battery.isPluggedIn { return .green }
        return battery.level <= 20 ? .red : .white
    }
}
