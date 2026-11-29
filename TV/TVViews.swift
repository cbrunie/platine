import SwiftUI

// MARK: À l'écoute

/// À l'écoute, rangé comme Musique : le nom de l'album en haut, la file d'attente en carrousel de
/// pochettes (le morceau en cours au centre, les suivants à droite ; en choisir un le lance), les
/// commandes, la barre de lecture, et en bas les paroles ou la file. En mode platine, le disque en
/// cours tourne au centre et les pochettes des suivants attendent leur tour.
/// Sans toucher la télécommande, tout s'efface au bout de quelques secondes : reste la musique.
struct TVNowPlaying: View {
    @Environment(Player.self) private var player
    @AppStorage("turntable") private var turntable = true
    @State private var lyrics = false
    @State private var idle = false
    @State private var touched = Date.now
    @State private var settling = Date.distantPast
    @FocusState private var focus: Focus?

    private enum Focus: Hashable { case track(Int), control(String) }
    private static let idleAfter: Duration = .seconds(6)
    private static let side: CGFloat = 440

    var body: some View {
        let track = player.current
        ZStack {
            if let track {
                if idle, turntable { resting(track) } else { playing(track) }
            } else {
                VStack(spacing: 40) {
                    Text("Platine à l'arrêt").font(.display(46, relativeTo: .largeTitle))
                    Button("Lire le bac", systemImage: "opticaldisc.fill") { Task { await player.playCrate() } }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { backdrop(track) }
        .animation(.easeInOut(duration: 0.6), value: idle)
        // Le moindre geste réveille l'écran ; sans geste, il se repose.
        // Le focus qui suit la bascule repos/éveil n'est pas un geste : sinon l'écran se réveillerait aussitôt.
        .onChange(of: focus) { if Date.now > settling { wake() } }
        .onChange(of: idle) { settling = .now.addingTimeInterval(1.5) }
        .onMoveCommand { _ in wake() }
        .task(id: touched) {
            try? await Task.sleep(for: Self.idleAfter)
            if !Task.isCancelled, player.isPlaying { idle = true }
        }
    }

    private func wake() {
        idle = false
        touched = .now
    }

    // MARK: Disposition

    /// La page éveillée ; au repos sans platine, seuls le carrousel et le morceau restent.
    private func playing(_ track: Track) -> some View {
        VStack(spacing: 0) {
            Text(track.album).font(.system(size: 28)).foregroundStyle(.secondary).oneLine()
                .padding(.top, 40)
            Group {
                if lyrics { LyricsView(track: track).frame(maxWidth: 1100) } else { carousel }
            }
            // Une hauteur fixe : les commandes dessous ne la chevauchent jamais.
            .frame(height: Self.side + 150)
            // Au repos, comme Musique : le carrousel seul, plus grand, au milieu de l'écran.
            .scaleEffect(idle ? 1.25 : 1, anchor: .top)
            .padding(.top, idle ? 90 : 20)
            Spacer(minLength: 0)
            if !idle {
                VStack(spacing: 22) {
                    controls
                    progress
                    HStack {
                        if let error = player.error {
                            Label("Le disque saute : \(error)", systemImage: "exclamationmark.triangle.fill")
                                .font(.callout).foregroundStyle(.yellow)
                        }
                        Spacer()
                        Picker("Affichage", selection: $lyrics) {
                            Image(systemName: "quote.bubble").tag(true)
                            Image(systemName: "list.bullet").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                        .focused($focus, equals: .control("view"))
                    }
                }
                .padding(.horizontal, 80)
                .padding(.bottom, 40)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
    }

    /// Au repos en mode platine : le disque qui tourne en grand, le morceau dessous.
    private func resting(_ track: Track) -> some View {
        // Un appui réveille l'écran, sans rien lancer.
        Button { wake() } label: {
            VStack(spacing: 40) {
                Turntable(cover: track.cover, isPlaying: player.isPlaying)
                    .frame(width: 720, height: 720)
                title(track, size: 34)
            }
        }
        .buttonStyle(.bubble)
        .focused($focus, equals: .control("resting"))
        .transition(.opacity)
    }

    /// Le morceau en cours au centre, les suivants à droite ; à gauche, rien, comme Musique.
    private var carousel: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(Array(player.queue.enumerated()).dropFirst(player.index), id: \.offset) { index, track in
                        Button { index == player.index ? player.toggle() : player.jump(to: index) } label: {
                            card(track, current: index == player.index)
                        }
                        .buttonStyle(.bubble)
                        .focused($focus, equals: .track(index))
                        .id(index)
                    }
                }
                .padding(.horizontal, (1920 - Self.side) / 2)
                .padding(.vertical, 20)
            }
            .scrollClipDisabled()
            .scrollIndicators(.never)
            .onChange(of: player.index) { _, index in withAnimation { proxy.scrollTo(index, anchor: .center) } }
        }
    }

    /// Une case du carrousel : le disque qui tourne (platine) ou la pochette pour le morceau en cours,
    /// la pochette pour les suivants.
    private func card(_ track: Track, current: Bool) -> some View {
        let side = current ? Self.side : Self.side * 0.86
        return CarouselCard(side: side) {
            if current, turntable {
                Turntable(cover: track.cover, isPlaying: player.isPlaying, showsArm: false)
            } else {
                Cover(path: track.cover, size: side, radius: 14)
            }
        } caption: {
            title(track, size: current ? 26 : 24, playing: current && player.isPlaying)
        }
    }

    private func title(_ track: Track, size: CGFloat, playing: Bool = false) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if playing { Image(systemName: "waveform").symbolEffect(.variableColor.iterative) }
                Text(track.title).oneLine()
            }
            .font(.system(size: size, weight: .medium))
            Text(track.artist).font(.system(size: size * 0.85)).foregroundStyle(.secondary).oneLine()
        }
        .multilineTextAlignment(.center)
    }

    /// Lecture/pause (Musique la laisse à la télécommande ; ici elle est aussi à l'écran), aléatoire,
    /// répétition et le mode platine, en ronds de verre sous le carrousel, à droite.
    private var controls: some View {
        HStack(spacing: 24) {
            Spacer()
            round(player.isPlaying ? "pause.fill" : "play.fill", "toggle") { player.toggle() }
            round("shuffle", "shuffle") { player.shuffleUpcoming() }
            round(player.repeatMode == .one ? "repeat.1" : "repeat", "repeat", on: player.repeatMode != .off) {
                player.repeatMode = switch player.repeatMode { case .off: .all; case .all: .one; case .one: .off }
            }
            Button { turntable.toggle() } label: {
                VinylGlyph().scaleEffect(1.4).frame(width: 66, height: 66)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .tint(turntable ? Color.sage : nil)
            .focused($focus, equals: .control("turntable"))
            .accessibilityLabel("Mode platine")
        }
    }

    private func round(_ symbol: String, _ id: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 26, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 66, height: 66)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .tint(on ? Color.sage : nil)
        .focused($focus, equals: .control(id))
    }

    private var progress: some View {
        VStack(spacing: 10) {
            ProgressView(value: min(player.elapsed, max(player.duration, 1)), total: max(player.duration, 1))
                .tint(.white)
            HStack {
                Text(clock(player.elapsed))
                Spacer()
                Text("-" + clock(max(player.duration - player.elapsed, 0)))
            }
            .font(.system(size: 22).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private func backdrop(_ track: Track?) -> some View {
        ZStack {
            Color.base100
            Cover(path: track?.cover, size: nil, radius: 0)
                .scaleEffect(2)
                .blur(radius: 80)
                .opacity(0.4)
        }
        .ignoresSafeArea()
    }
}

/// Une case du carrousel : son visuel, qui grandit au focus, et sa légende dessous.
private struct CarouselCard<Art: View, Caption: View>: View {
    let side: CGFloat
    @ViewBuilder let art: Art
    @ViewBuilder let caption: Caption
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(spacing: 26) {
            art
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(focused ? 0.55 : 0.3), radius: focused ? 30 : 14, y: focused ? 20 : 8)
                .scaleEffect(focused ? 1.06 : 1)
            caption.frame(width: side)
        }
        .animation(.easeOut(duration: 0.18), value: focused)
    }
}

// MARK: Grilles

/// Une case de `TVGrid` : la pochette, son titre et une ligne dessous. Elle grandit et prend une
/// ombre quand sa case a le focus, comme les vignettes de Coulisse (`FocusLiftStyle`).
struct TVGridCell<Artwork: View>: View {
    let title: String
    let subtitle: String?
    let focused: Bool
    @ViewBuilder let artwork: Artwork

    /// Cinq pochettes par ligne à côté de la liste des tris.
    static var side: CGFloat { 230 }
    /// La place du soulèvement au focus, autour de la pochette.
    static var lift: CGFloat { 18 }
    static var size: CGSize { CGSize(width: side, height: side + lift * 2 + 8 + 80) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            artwork
                .frame(width: Self.side, height: Self.side)
                .clipShape(.rect(cornerRadius: 12))
                .scaleEffect(focused ? 1.08 : 1)
                .shadow(color: .black.opacity(focused ? 0.55 : 0), radius: focused ? 24 : 0, y: focused ? 16 : 0)
                .animation(.easeOut(duration: 0.18), value: focused)
                .padding(.vertical, Self.lift)
            Text(title).font(.system(size: 24, weight: .medium)).lineLimit(1)
            if let subtitle { Text(subtitle).font(.system(size: 21)).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(width: Self.side, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// La grille en cours de chargement : des pochettes vides à la place des vraies, pas un sablier.
struct TVGridSkeleton: View {
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: TVGridCell<EmptyView>.side), spacing: 40, alignment: .leading)],
                      alignment: .leading, spacing: 40) {
                ForEach(0 ..< 15, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        RoundedRectangle(cornerRadius: 12).fill(Color.base300)
                            .frame(width: TVGridCell<EmptyView>.side, height: TVGridCell<EmptyView>.side)
                        Capsule().fill(Color.base300).frame(width: 170, height: 20)
                        Capsule().fill(Color.base300).frame(width: 110, height: 16)
                    }
                    .pulsing()
                }
            }
            .padding(.horizontal, 80)
            .padding(.top, TVGridCell<EmptyView>.lift + 40)
        }
        .scrollDisabled(true)
        .allowsHitTesting(false)
    }
}
