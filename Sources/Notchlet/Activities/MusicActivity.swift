import SwiftUI

/// Activité de fond : le morceau en cours, de chaque côté de l'encoche.
struct MusicActivity: Activity {
    let media: MediaManager
    let levels: AudioLevelManager

    let id = "music"
    var closedView: AnyView { AnyView(MusicClosedView(media: media, levels: levels)) }
    var compactView: AnyView? { AnyView(ArtworkImage(media: media, size: 20, cornerRadius: 4)) }
}

private struct MusicClosedView: View {
    @ObservedObject var media: MediaManager
    let levels: AudioLevelManager
    @AppStorage(SettingsKey.musicColorStyle) private var style = MusicColorStyle.artwork

    var body: some View {
        if media.track != nil {
            HStack {
                ArtworkImage(media: media, size: 20, cornerRadius: 4)
                Spacer()
                MusicBars(levels: levels, isPlaying: media.isPlaying, color: style.accent(from: media.accentColor))
            }
        }
    }
}

/// L'onde sonore réelle si la capture tourne, sinon l'égaliseur animé.
struct MusicBars: View {
    @ObservedObject var levels: AudioLevelManager
    let isPlaying: Bool
    let color: Color

    var body: some View {
        if levels.isCapturing {
            HStack(spacing: 2) {
                ForEach(levels.levels.indices, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: 3 + 13 * CGFloat(levels.levels[index]))
                }
            }
            .frame(height: 16)
            .animation(.linear(duration: 0.08), value: levels.levels)
        } else {
            EqualizerBars(isPlaying: isPlaying, color: color)
        }
    }
}

/// Petites barres animées façon égaliseur. Le mouvement est confié à Core Animation : c'est
/// macOS qui anime les barres, Notchlet ne redessine rien pendant la musique.
struct EqualizerBars: View {
    var isPlaying: Bool
    var color: Color
    /// Les tests dessinent l'île avec `ImageRenderer`, qui ne sait pas dessiner une vue AppKit.
    static var drawsStatic = false

    var body: some View {
        if isPlaying && !Self.drawsStatic {
            AnimatedBars(color: NSColor(color)).frame(width: 18, height: 16)
        } else {
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(color).frame(width: 3, height: isPlaying ? CGFloat([6, 12, 9, 14][i]) : 3)
                }
            }
            .frame(height: 16)
        }
    }
}

/// `NSViewRepresentable` place une vue AppKit dans SwiftUI, ici pour accéder à ses calques.
private struct AnimatedBars: NSViewRepresentable {
    let color: NSColor

    func makeNSView(context: Context) -> BarsView { BarsView() }

    func updateNSView(_ view: BarsView, context: Context) {
        // Sans transaction, Core Animation ajouterait un fondu à chaque changement de couleur.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.bars.forEach { $0.backgroundColor = color.cgColor }
        CATransaction.commit()
    }

    final class BarsView: NSView {
        let bars = (0..<4).map { _ in CALayer() }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for (index, bar) in bars.enumerated() {
                bar.cornerRadius = 1.5
                bar.bounds = CGRect(x: 0, y: 0, width: 3, height: 4)
                bar.position = CGPoint(x: 1.5 + CGFloat(index) * 5, y: 8)
                let bounce = CABasicAnimation(keyPath: "bounds.size.height")
                bounce.fromValue = 5
                bounce.toValue = 13
                // Des durées un peu différentes : les barres ne retombent jamais toutes ensemble.
                bounce.duration = [0.65, 0.8, 0.7, 0.9][index]
                bounce.autoreverses = true
                bounce.repeatCount = .infinity
                bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                // Chaque barre part à un autre moment du mouvement.
                bounce.timeOffset = Double(index) * 0.5
                // 20 images par seconde : assez pour un mouvement lent, et moins de travail pour macOS.
                bounce.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 20)
                // Sinon l'animation disparaît quand la fenêtre est masquée, et ne revient pas.
                bounce.isRemovedOnCompletion = false
                bar.add(bounce, forKey: "bounce")
                layer?.addSublayer(bar)
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

        /// Les clics traversent les barres, comme avec les formes SwiftUI d'avant.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Barre de progression : un clic ou un glissement change la position. La vue ne se
/// redessine qu'une fois par seconde, et seulement quand l'île est ouverte.
struct TrackProgressBar: View {
    let progress: PlaybackProgress
    let isPlaying: Bool
    let color: Color
    let onSeek: (TimeInterval) -> Void

    /// Position sous le doigt pendant un glissement. La commande ne part qu'au relâchement,
    /// pour ne pas envoyer une commande au lecteur à chaque mouvement.
    @State private var draggedPosition: TimeInterval?
    /// Vrai pendant le geste. macOS peut annuler un glissement (trackpad, clic appuyé) sans
    /// appeler `onEnded` : ce drapeau revient alors à faux, et on envoie quand même la position.
    @GestureState private var isDragging = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let position = draggedPosition ?? progress.position(at: context.date, isPlaying: isPlaying)
            HStack(spacing: 8) {
                time(position)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.2))
                        Capsule()
                            .fill(color)
                            .frame(width: proxy.size.width * position / progress.duration)
                    }
                    .frame(height: draggedPosition == nil ? 4 : 6)
                    .frame(maxHeight: .infinity)
                    // Toute la hauteur réagit au clic : 4 points seraient difficiles à viser.
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isDragging) { _, state, _ in state = true }
                            .onChanged { draggedPosition = seekPosition(at: $0.location.x, width: proxy.size.width) }
                            .onEnded {
                                onSeek(seekPosition(at: $0.location.x, width: proxy.size.width))
                                draggedPosition = nil
                            }
                    )
                }
                .frame(height: 14)
                // Le temps restant, comme dans la plupart des lecteurs.
                time(progress.duration - position, prefix: "-")
            }
        }
        .onChange(of: isDragging) { dragging in
            // Geste annulé : `onEnded` n'a pas vidé la position glissée.
            guard !dragging, let position = draggedPosition else { return }
            onSeek(position)
            draggedPosition = nil
        }
    }

    private func seekPosition(at x: CGFloat, width: CGFloat) -> TimeInterval {
        progress.duration * min(max(x / width, 0), 1)
    }

    private func time(_ seconds: TimeInterval, prefix: String = "") -> some View {
        Text(prefix + Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.7))
    }
}
