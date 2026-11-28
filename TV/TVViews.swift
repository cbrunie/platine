import SwiftUI

// MARK: À l'écoute

/// La platine en grand, à gauche ; le morceau et ses commandes à droite.
struct TVNowPlaying: View {
    @Environment(Player.self) private var player

    var body: some View {
        let track = player.current
        HStack(spacing: 100) {
            Turntable(cover: track?.cover, isPlaying: player.isPlaying)
                .frame(width: 760, height: 760)
            VStack(alignment: .leading, spacing: 22) {
                Text(track?.title ?? "Platine à l'arrêt")
                    .font(.display(33, relativeTo: .largeTitle))
                    .lineLimit(2)
                if let track {
                    Text(track.artist).font(.title2).foregroundStyle(.secondary)
                    Text(track.album).font(.title3).foregroundStyle(.secondary)
                    VStack(spacing: 8) {
                        ProgressView(value: min(player.elapsed, max(player.duration, 1)), total: max(player.duration, 1))
                            .tint(Color.sage)
                        HStack {
                            Text(clock(player.elapsed))
                            Spacer()
                            Text("-" + clock(max(player.duration - player.elapsed, 0)))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                    .padding(.top, 20)
                    HStack(spacing: 30) {
                        Button { player.previous() } label: { Image(systemName: "backward.fill") }
                        Button { player.toggle() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .contentTransition(.symbolEffect(.replace))
                        }
                        Button { player.next() } label: { Image(systemName: "forward.fill") }
                    }
                    if let next = player.upcoming.first {
                        Text("À suivre : \(next.title) · \(next.artist)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .oneLine()
                    }
                    if let error = player.error {
                        Label("Le disque saute : \(error)", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.yellow)
                    }
                } else {
                    Button("Lire le bac", systemImage: "opticaldisc.fill") { Task { await player.playCrate() } }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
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
