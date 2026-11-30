import SwiftUI

/// À l'écoute en mode platine, comme chez soi : la platine à gauche, et à droite l'étagère où l'on
/// cherche le prochain disque. Les pochettes y sont rangées serrées, tournées vers la platine ;
/// celle qu'on regarde vient de face, et son disque sort un peu par la gauche une fois qu'on s'y
/// arrête. Les morceaux déjà passés sont rangés avant les suivants : on y remonte vers la gauche.
///
/// Un seul objet prend le focus et gère gauche / droite lui-même (`browsing`, tenu par la page) :
/// rien n'est mis en page ni ne change de taille, chaque pochette a une pose calculée. C'est ce qui
/// rend le parcours net : pas de disque sauté, pas de rangée qui se décale sous le focus.
struct VinylDeck: View {
    let queue: [Track]
    let current: Int
    /// Le disque qu'on regarde sur l'étagère ; nil : la platine.
    let browsing: Int?
    /// Le focus est sur la platine ou l'étagère.
    let active: Bool
    let playing: Bool
    /// On repasse aux pochettes : la pochette remonte sur le disque.
    let closing: Bool
    /// Sans légendes (pendant « Infos »).
    let quiet: Bool
    let idle: Bool

    /// La pochette du morceau en cours, posée sur la platine à l'arrivée puis descendue.
    @State private var sleeved = true
    /// On s'est arrêté sur un disque : il sort de sa pochette.
    @State private var settled = false

    static let side: CGFloat = 520
    private static let platter: CGFloat = 560
    private static let platterCenter = CGPoint(x: 370, y: 250)
    /// Le centre de la pochette qu'on regarde.
    private static let openX: CGFloat = 1290
    private static let motion = Animation.spring(response: 0.36, dampingFraction: 0.88)

    private var looking: Int? { active ? browsing : nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            platterView
            ForEach(shown, id: \.self) { index in sleeve(index) }
            disc
            captions
        }
        .frame(width: 1920, height: 630, alignment: .topLeading)
        .animation(Self.motion, value: looking)
        .animation(Self.motion, value: current)
        .task(id: looking) {
            settled = false
            try? await Task.sleep(for: .seconds(0.32))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.3)) { settled = true } }
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.5).delay(0.15)) { sleeved = false } }
        .onChange(of: closing) { _, closing in withAnimation(.easeInOut(duration: 0.4)) { sleeved = closing } }
    }

    // MARK: Platine

    private var platterView: some View {
        ZStack {
            Turntable(cover: queue.indices.contains(current) ? queue[current].cover : nil,
                      isPlaying: playing && !sleeved, showsArm: true, glass: false)
                .frame(width: Self.platter, height: Self.platter)
            // Le focus sur la platine : un liseré, pas d'ombre (elle se recalculerait à chaque tour).
            Circle().strokeBorder(.white.opacity(active && looking == nil ? 0.55 : 0), lineWidth: 4)
                .frame(width: Self.platter + 18, height: Self.platter + 18)
                .animation(.easeOut(duration: 0.15), value: active && looking == nil)
            Cover(path: queue.indices.contains(current) ? queue[current].cover : nil, size: Self.side, radius: 12)
                .offset(y: sleeved ? 0 : 200)
                .opacity(sleeved ? 1 : 0)
        }
        .position(Self.platterCenter)
    }

    // MARK: Étagère

    /// Les autres morceaux, dans l'ordre de la file : les passés puis les suivants.
    private func rank(_ index: Int) -> Int { index < current ? index : index - 1 }

    /// Seulement ce qui peut se voir : une douzaine de pochettes autour de ce qu'on regarde.
    private var shown: [Int] {
        let center = looking.map(rank) ?? current + 6
        return queue.indices.filter { $0 != current && abs(rank($0) - center) <= 12 }
    }

    private struct Pose {
        var x: CGFloat
        var angle = 0.0
        var scale: CGFloat = 1
        var z = 0.0
        var dim = 0.0
        var opacity = 1.0
    }

    /// La largeur à l'écran d'une pochette rangée, tournée de `angle`.
    private static func width(_ angle: Double) -> CGFloat { side * 0.88 * cos(angle * .pi / 180) }

    /// Où est une pochette : de face si on la regarde ; sinon rangée à gauche ou à droite de celle
    /// qu'on regarde ; sans regard, toutes rangées à droite de la platine. `near` est son bord proche,
    /// à droite : la pochette regarde la platine, son côté gauche s'éloigne.
    private func pose(_ index: Int) -> Pose {
        func shelved(near: CGFloat, angle: Double, z: Double, dim: Double, opacity: Double = 1) -> Pose {
            Pose(x: near - Self.width(angle) / 2, angle: -angle, scale: 0.88, z: z, dim: min(dim, 0.7), opacity: opacity)
        }
        guard let looking else {
            // Rien de regardé : les suivants rangés, les passés glissés derrière le premier.
            let ahead = index - current - 1
            if ahead < 0 { return shelved(near: 1010, angle: 62, z: 0, dim: 0.5, opacity: 0) }
            return shelved(near: 1010 + CGFloat(ahead) * 46, angle: 62, z: 100 - Double(ahead), dim: 0.08 + 0.05 * Double(ahead))
        }
        let step = rank(index) - rank(looking)
        if step == 0 { return Pose(x: Self.openX, z: 500) }
        if step < 0 {
            // À gauche de celle qu'on regarde : trois tranches serrées contre la platine.
            let n = -step
            return shelved(near: 860 - CGFloat(n - 1) * 36, angle: 74, z: 100 + Double(n),
                           dim: 0.3 + 0.12 * Double(n - 1) + (index < current ? 0.15 : 0), opacity: n <= 3 ? 1 : 0)
        }
        let near = Self.openX + Self.side / 2 + 30 + Self.width(68) + CGFloat(step - 1) * 46
        return shelved(near: near, angle: 68, z: 100 - Double(step), dim: 0.2 + 0.06 * Double(step - 1))
    }

    private func sleeve(_ index: Int) -> some View {
        let pose = pose(index)
        return Cover(path: queue[index].cover, size: Self.side, radius: 10)
            // Un voile, pas un filtre : rien à recalculer pendant le mouvement.
            .overlay { Color.black.opacity(pose.dim).clipShape(.rect(cornerRadius: 10)) }
            .scaleEffect(pose.scale)
            .rotation3DEffect(.degrees(pose.angle), axis: (x: 0, y: 1, z: 0), perspective: 0.3)
            .opacity(pose.opacity)
            .position(x: pose.x, y: Self.side / 2)
            .zIndex(pose.z)
    }

    /// Le disque de la pochette qu'on regarde : caché derrière elle, il sort par la gauche quand on s'arrête.
    @ViewBuilder private var disc: some View {
        if let looking, queue.indices.contains(looking) {
            Disc(cover: queue[looking].cover)
                .frame(width: Self.side * 0.92, height: Self.side * 0.92)
                .position(x: Self.openX - (settled ? 170 : 0), y: Self.side / 2)
                .opacity(settled ? 1 : 0)
                .zIndex(499)
                .id(looking)
                .transition(.identity)
        }
    }

    // MARK: Légendes

    private var captions: some View {
        ZStack(alignment: .topLeading) {
            if queue.indices.contains(current) {
                caption(queue[current], playing: true)
                    .position(x: Self.platterCenter.x, y: Self.platterCenter.y + Self.platter / 2 + 54)
            }
            if let looking, queue.indices.contains(looking) {
                caption(queue[looking], playing: false)
                    .position(x: Self.openX, y: Self.side + 54)
                    .id(looking)
                    .transition(.opacity)
            }
        }
        .opacity(quiet ? 0 : 1)
    }

    private func caption(_ track: Track, playing current: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                if current { Equalizer(playing: playing).frame(width: 26, height: 22) }
                Text(track.title).oneLine()
            }
            .font(.system(size: 26, weight: .medium))
            Text(current && idle ? "\(track.artist) — \(track.album)" : track.artist)
                .font(.system(size: 26)).foregroundStyle(.secondary).oneLine()
        }
        .frame(width: Self.side)
    }
}

/// Un disque simple, sans verre ni bras : celui qu'on aperçoit hors de sa pochette.
struct Disc: View {
    let cover: String?

    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.width
            ZStack {
                Circle().fill(Color(white: 0.08))
                ForEach([0.1, 0.2, 0.3], id: \.self) { inset in
                    Circle().strokeBorder(.white.opacity(0.06), lineWidth: 1).padding(side * inset)
                }
                Cover(path: cover, size: side * 0.33, radius: side * 0.165)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Un bouton sans habillage : son contenu dessine lui-même le focus.
struct BareStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
