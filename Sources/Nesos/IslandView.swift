import SwiftUI
import AppKit

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @Namespace private var ns

    var body: some View {
        let mode = model.mode
        let accent = model.nowPlaying.accent
        let shape = NotchShape(ear: model.ear, bottomRadius: model.bottomRadius)

        let glass = mode == .expanded
        let notchH = model.notchSize.height
        let h = max(model.size.height, 1)
        let solidEnd = min(1, (notchH + 18) / h)
        let fadeEnd = max(solidEnd + 0.05, 0.5)   // da metà in giù solo vetro
        let glassTint = min(0.5, max(0, UserDefaults.standard.object(forKey: "glassTint") as? Double ?? 0.22))

        ZStack(alignment: .top) {
            // Nero pieno da compatta; da espansa il nero sfuma in vetro (Liquid Glass)
            if glass {
                GlassLayer(shape: shape)
                    .transition(.opacity)
            }
            LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: glass ? solidEnd : 1),
                .init(color: .black.opacity(glass ? 0 : 1), location: glass ? fadeEnd : 1),
                .init(color: .black.opacity(glass ? 0 : 1), location: 1)
            ], startPoint: .top, endPoint: .bottom)

            if glass {
                // Arancione Golden Gate solo sul fondo: sale dal bordo e svanisce
                // prima del centro, che resta vetro trasparente
                LinearGradient(stops: [
                    .init(color: Color.goldenGate.opacity(0), location: 0.80),
                    .init(color: Color.goldenGate.opacity(glassTint), location: 1)
                ], startPoint: .top, endPoint: .bottom)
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
                case .hud:
                    if let state = model.hud.current {
                        HUDView(state: state, notchHeight: model.notchSize.height)
                    }
                case .timer:
                    CompactTimerView(timer: model.timer, height: model.notchSize.height)
                case .timerAlert:
                    TimerAlertView(text: model.timer.alert ?? "",
                                   color: model.timer.phase?.color ?? .white,
                                   notchHeight: model.notchSize.height)
                case .device:
                    if let info = model.audio.banner {
                        DeviceBannerView(audio: model.audio, info: info, notchHeight: model.notchSize.height)
                    }
                case .expanded:
                    ExpandedView(model: model, ns: ns)
                }
            }
            .padding(.horizontal, model.ear)
            // Sul vetro testi e icone hanno un'ombra leggera per staccarsi dallo sfondo
            .shadow(color: .black.opacity(glass ? 0.55 : 0), radius: 2.5, x: 0, y: 1)
            .id(mode)
            .transition(AnyTransition.asymmetric(
                insertion: AnyTransition(.blurReplace).combined(with: .scale(scale: 0.9, anchor: .top)),
                removal: AnyTransition(.blurReplace).combined(with: .opacity)))
        }
        .frame(width: model.size.width, height: model.size.height)
        .clipShape(shape)
        .overlay(
            // Filo di luce solo sul bordo in basso, dove l'isola è già vetro
            shape.stroke(Color.white.opacity(0.55), lineWidth: 1.5)
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: fadeEnd * 0.8),
                    .init(color: .black, location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .opacity(glass ? 1 : 0)
                .allowsHitTesting(false)
        )
        .background(
            // Da espansa niente nero sotto: coprirebbe il vetro
            shape.fill(Color.black.opacity(glass ? 0 : 1))
        )
        .animation(.spring(response: 0.45, dampingFraction: 0.74), value: mode)
        .animation(.easeInOut(duration: 0.6), value: accent)
        .contextMenu {
            Button(LoginItem.isEnabled ? "✓ Avvia al login" : "Avvia al login") { LoginItem.toggle() }
            Button("Richiedi accesso alla musica") { model.nowPlaying.requestAccessManually() }
            Button("Impostazioni…") {
                NotificationCenter.default.post(name: .nesosOpenSettings, object: nil)
            }
            Divider()
            Menu("Timer") {
                Button("Pomodoro (25 + 5)") { model.timer.startPomodoro() }
                Divider()
                ForEach([5, 10, 15, 30, 45, 60], id: \.self) { m in
                    Button("\(m) minuti") { model.timer.startTimer(minutes: m) }
                }
                if model.timer.isActive {
                    Divider()
                    Button(model.timer.isPaused ? "Riprendi" : "Pausa") { model.timer.togglePause() }
                    Button("Ferma timer") { model.timer.stop() }
                }
            }
            Button(BrowserMedia.isOn ? "✓ Musica dai browser (YouTube, SoundCloud)" : "Musica dai browser (YouTube, SoundCloud)") {
                BrowserMedia.isOn.toggle()
            }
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

// MARK: - Colori

extension Color {
    /// Colore di evidenziazione scelto in Impostazioni di Sistema > Aspetto
    static var system: Color { Color(nsColor: .controlAccentColor) }
    /// International Orange del Golden Gate
    static let goldenGate = Color(red: 0.94, green: 0.33, blue: 0.16)
}

// MARK: - Vetro

/// Materiale di sistema che sfoca quello che c'è dietro la finestra.
/// `.active` fisso: il pannello non diventa mai finestra principale e senza
/// questo il materiale si spegnerebbe in grigio piatto.
/// Regolabile senza ricompilare:
///   glassStyle   0 = Liquid Glass chiaro, 1 = Liquid Glass normale,
///                2 = materiale HUD, 3 = materiale schermo intero
///   glassOpacity da 0 (invisibile) a 1 (pieno)
struct GlassLayer: View {
    let shape: NotchShape

    var body: some View {
        let d = UserDefaults.standard
        let style = d.object(forKey: "glassStyle") as? Int ?? 0
        let alpha = min(1, max(0, d.object(forKey: "glassOpacity") as? Double ?? 0.6))
        Group {
            if style <= 1 {
                SystemGlass(shape: shape, clear: style == 0)
            } else {
                GlassBackdrop(material: style == 3 ? .fullScreenUI : .hudWindow)
            }
        }
        .opacity(alpha)
    }
}

struct SystemGlass: View {
    let shape: NotchShape
    let clear: Bool

    var body: some View {
        if #available(macOS 26.0, *) {
            if clear {
                Color.clear.glassEffect(Glass.clear, in: shape)
            } else {
                Color.clear.glassEffect(Glass.regular, in: shape)
            }
        } else {
            GlassBackdrop(material: .hudWindow)
        }
    }
}

struct GlassBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.isEmphasized = false
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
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
                if model.timer.isActive {
                    TimerChip(timer: model.timer, hover: model.hover)
                } else {
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        Text(ctx.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            .lineLimit(1)
                    }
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
                        IdleCard(note: model.nowPlaying.permissionNote, timer: model.timer)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 1)
                    .padding(.vertical, 6)

                InfoColumn(weather: model.weather,
                           calendar: model.calendar,
                           accent: Color.system)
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

                HStack(spacing: 12) {
                    if !track.player.isBrowser {
                        ControlButton("shuffle", id: "shuffle", size: 13, hover: hover,
                                      active: track.shuffle, tint: accent) { onCommand(.toggleShuffle) }
                    }
                    ControlButton("backward.fill", id: "prev", hover: hover) { onCommand(.previous) }
                    ControlButton(track.isPlaying ? "pause.fill" : "play.fill", id: "play", size: 22, hover: hover) {
                        onCommand(.playPause)
                    }
                    ControlButton("forward.fill", id: "next", hover: hover) { onCommand(.next) }
                    if !track.player.isBrowser {
                        ControlButton(track.repeatMode == .one ? "repeat.1" : "repeat", id: "repeat", size: 13, hover: hover,
                                      active: track.repeatMode != .off, tint: accent) { onCommand(.cycleRepeat) }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct IdleCard: View {
    let note: String?
    @ObservedObject var timer: FocusTimer

    var body: some View {
        HStack(alignment: .center, spacing: 22) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                if timer.isActive {
                    BigTimer(timer: timer, now: ctx.date)
                } else {
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 50, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.65)],
                                                        startPoint: .top, endPoint: .bottom))
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if timer.isActive {
                    HStack(spacing: 8) {
                        PillButton(timer.isPaused ? "Riprendi" : "Pausa",
                                   symbol: timer.isPaused ? "play.fill" : "pause.fill") { timer.togglePause() }
                        PillButton("Ferma", symbol: "stop.fill") { timer.stop() }
                    }
                } else {
                    Label("Niente in riproduzione", systemImage: "music.note")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.5))
                    HStack(spacing: 8) {
                        PillButton("Apri Musica", symbol: "play.circle.fill") {
                            NSWorkspace.shared.openApplication(
                                at: URL(fileURLWithPath: "/System/Applications/Music.app"),
                                configuration: NSWorkspace.OpenConfiguration(),
                                completionHandler: nil)
                        }
                        PillButton("Focus 25′", symbol: "brain.head.profile") { timer.startPomodoro() }
                    }
                }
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

struct PillButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    init(_ title: String, symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}

// MARK: - HUD volume e luminosità

struct HUDView: View {
    let state: HUDController.State
    let notchHeight: CGFloat

    private var symbol: String {
        switch state.kind {
        case .mute: return "speaker.slash.fill"
        case .brightness: return "sun.max.fill"
        case .volume:
            if state.level < 0.01 { return "speaker.fill" }
            if state.level < 0.34 { return "speaker.wave.1.fill" }
            if state.level < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        }
    }

    private var tint: Color {
        switch state.kind {
        case .brightness: return Color(red: 0.98, green: 0.75, blue: 0.14)
        case .mute: return Color.white.opacity(0.45)
        case .volume: return Color.white
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24)
                    .contentTransition(.symbolEffect(.replace))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.16))
                        Capsule()
                            .fill(state.kind == .brightness ? tint : Color.white)
                            .frame(width: g.size.width * CGFloat(state.kind == .mute ? 0 : state.level))
                            .animation(.spring(response: 0.25, dampingFraction: 0.85), value: state.level)
                    }
                }
                .frame(height: 6)
                Text(state.kind == .mute ? "Muto" : "\(Int((state.level * 100).rounded()))%")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(state.kind == .mute ? Color.white.opacity(0.5) : Color.white)
                    .frame(width: 40, alignment: .trailing)
            }
            .padding(.horizontal, 18)
            .frame(maxHeight: .infinity)
        }
    }
}

// MARK: - Timer

struct ProgressRing: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 3

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct BigTimer: View {
    @ObservedObject var timer: FocusTimer
    let now: Date

    var body: some View {
        let color = timer.phase?.color ?? .white
        HStack(spacing: 14) {
            ProgressRing(progress: timer.progress(at: now), color: color, lineWidth: 5)
                .frame(width: 46, height: 46)
                .overlay(Image(systemName: timer.phase?.symbol ?? "timer")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color))
            VStack(alignment: .leading, spacing: 2) {
                Text(countdownString(timer.remaining(at: now)))
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(timer.isPaused ? Color.white.opacity(0.45) : Color.white)
                HStack(spacing: 6) {
                    Text(timer.isPaused ? "\(timer.phase?.rawValue ?? "") · in pausa" : (timer.phase?.rawValue ?? ""))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(color)
                    if timer.isPomodoroRunning {
                        HStack(spacing: 3) {
                            ForEach(0..<4, id: \.self) { i in
                                Circle()
                                    .fill(i < timer.completedFocus % 4 ? color : Color.white.opacity(0.2))
                                    .frame(width: 5, height: 5)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct CompactTimerView: View {
    @ObservedObject var timer: FocusTimer
    let height: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let color = timer.phase?.color ?? .white
            HStack {
                ProgressRing(progress: timer.progress(at: ctx.date), color: color, lineWidth: 2.5)
                    .frame(width: 16, height: 16)
                Spacer(minLength: 0)
                Text(countdownString(timer.remaining(at: ctx.date)))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(timer.isPaused ? Color.white.opacity(0.45) : color)
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 10)
            .frame(height: height)
        }
    }
}

struct TimerChip: View {
    @ObservedObject var timer: FocusTimer
    @ObservedObject var hover: HoverState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let color = timer.phase?.color ?? .white
            HStack(spacing: 6) {
                ProgressRing(progress: timer.progress(at: ctx.date), color: color, lineWidth: 2)
                    .frame(width: 12, height: 12)
                Text("\(timer.phase?.rawValue ?? "") · \(countdownString(timer.remaining(at: ctx.date)))")
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .lineLimit(1)
                ControlButton(timer.isPaused ? "play.fill" : "pause.fill", id: "tpause", size: 9,
                              box: CGSize(width: 20, height: 20), hover: hover) { timer.togglePause() }
                ControlButton("xmark", id: "tstop", size: 9,
                              box: CGSize(width: 20, height: 20), hover: hover) { timer.stop() }
            }
        }
    }
}

struct TimerAlertView: View {
    let text: String
    let color: Color
    let notchHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)
            HStack(spacing: 10) {
                Image(systemName: "bell.fill")
                    .symbolEffect(.bounce, value: text)
                Text(text)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(color)
            .frame(maxHeight: .infinity)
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
            HStack(spacing: 9) {
                Image(systemName: w.symbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 24))
                    .frame(width: 30)
                Text("\(Int(w.temperature.rounded()))°")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white)
                VStack(alignment: .leading, spacing: 0) {
                    Text(weather.place.isEmpty ? w.label : weather.place)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.85))
                    Text("\(w.label) · \(Int(w.low.rounded()))°/\(Int(w.high.rounded()))°")
                        .font(.system(size: 11, design: .rounded))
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

    /// Oggi al centro, grande e in grassetto nel colore di sistema; gli altri giorni
    /// bianchi e sempre più tenui man mano che si allontanano.
    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        HStack(spacing: 0) {
            ForEach(-3...3, id: \.self) { offset in
                let day = cal.date(byAdding: .day, value: offset, to: today) ?? today
                let isToday = offset == 0
                let fade = isToday ? 1.0 : max(0.18, 0.85 - 0.22 * Double(abs(offset) - 1))
                VStack(spacing: 2) {
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 9, weight: isToday ? .bold : .medium, design: .rounded))
                        .foregroundStyle(isToday ? accent : Color.white.opacity(fade * 0.55))
                    Text(day.formatted(.dateTime.day()))
                        .font(.system(size: isToday ? 18 : 12, weight: isToday ? .heavy : .semibold, design: .rounded))
                        .foregroundStyle(isToday ? accent : Color.white.opacity(fade))
                        .frame(height: 22)
                    Circle()
                        .fill(eventDays.contains(day) ? (isToday ? accent : Color.white.opacity(fade)) : Color.clear)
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
    /// nil = pulsante normale; true/false = interruttore (casuale, ripeti)
    let active: Bool?
    let tint: Color
    let action: () -> Void
    private var hovering: Bool { hover.id == id }

    let box: CGSize

    init(_ symbol: String, id: String, size: CGFloat = 15, box: CGSize = CGSize(width: 38, height: 34),
         hover: HoverState, active: Bool? = nil, tint: Color = .white, action: @escaping () -> Void) {
        self.symbol = symbol
        self.id = id
        self.size = size
        self.box = box
        self.hover = hover
        self.active = active
        self.tint = tint
        self.action = action
    }

    private var foreground: Color {
        switch active {
        case .none: return .white
        case .some(true): return tint == .white ? .white : tint
        case .some(false): return Color.white.opacity(0.45)
        }
    }

    private var fill: Color {
        if active == true { return tint.opacity(0.22) }
        return Color.white.opacity(hovering ? 0.12 : 0)
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(foreground)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: box.width, height: box.height)
                .background(Circle().fill(fill))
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

/// Interruttore per la musica dai browser (letto da NowPlayingService).
enum BrowserMedia {
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: "browserMedia") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "browserMedia")
            Log.write("musica dai browser: \(newValue ? "attiva" : "disattiva")")
        }
    }
}

extension Notification.Name {
    static let nesosOpenSettings = Notification.Name("NesosOpenSettings")
}
