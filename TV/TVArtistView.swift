import SwiftUI

/// Un artiste sur Apple TV, comme dans Musique (mesuré sur ses captures, en points d'un écran
/// 1920 × 1080) : sa photo en plein écran, la lecture et son nom en bas à gauche, le cœur pour le
/// suivre à droite ; dessous, la dernière sortie et le classement des morceaux, ses albums
/// indispensables, ses albums, ses singles et EP, sa playlist, « À propos » et les artistes
/// similaires. En descendant, la photo se floute derrière la page.
/// Un morceau qu'on a se lit ; un morceau qu'on n'a pas ouvre le panneau du bas pour le demander.
struct TVArtistView: View {
    let artist: ArtistRef

    @Environment(\.client) private var client
    @Environment(Player.self) private var player
    @State private var info: Artist?
    @State private var discography: Discography?
    @State private var topSongs: [TopSong]?
    @State private var topAlbums: [TopAlbum] = []
    @State private var similar: [SimilarArtist] = []
    @State private var bio: String?
    /// Ses morceaux phares qu'on a, dans l'ordre du classement : nil tant qu'on cherche.
    @State private var owned: [Track]?
    @State private var followed = false
    @State private var scrolled = false
    @State private var asking: TopSong?
    @State private var readsBio = false

    private static let margin: CGFloat = 80
    private static let gap: CGFloat = 40

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // La photo occupe l'écran : le nom arrive en bas, les cartes juste dessous.
                Color.clear.frame(height: 600)
                header
                VStack(alignment: .leading, spacing: 56) {
                    firstRow
                    if let discography {
                        essentials(discography)
                        releases("Albums", discography.albums)
                        releases("Singles et EP", discography.singles + discography.eps)
                    }
                    playlist
                    about
                    similarArtists
                }
                .padding(.bottom, 80)
            }
        }
        .scrollClipDisabled()
        .defaultScrollAnchor(DebugScreen.anchor)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 120 } action: { _, new in scrolled = new }
        .background { backdrop }
        .ignoresSafeArea()
        .disabled(asking != nil)
        .overlay(alignment: .bottom) {
            if let song = asking {
                RequestPanel(song: song, artist: artist) { asking = nil }
                    .padding(.horizontal, Self.margin)
                    .padding(.bottom, 68)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onExitCommand { asking = nil }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: asking?.title)
        .animation(.easeInOut(duration: 0.4), value: scrolled)
        .fullScreenCover(isPresented: $readsBio) { BioView(name: artist.name, text: bio ?? "") }
        .toolbar(.hidden, for: .navigationBar)
        .task { await DroppedNeedle.$fromDisk.withValue(true) { await load() }; await load() }
    }

    // MARK: En-tête

    private var image: String? { info?.fanartUrl ?? info?.thumbUrl ?? info?.image ?? DroppedNeedle.artistImage(artist.id) }

    /// La photo fixe derrière toute la page ; floutée et assombrie dès qu'on descend.
    private var backdrop: some View {
        ZStack {
            Color.base100
            Cover(path: image, size: nil, radius: 0, fills: true)
                .blur(radius: scrolled ? 50 : 0)
                .scaleEffect(scrolled ? 1.1 : 1)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            Color.black.opacity(scrolled ? 0.35 : 0)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 28) {
            Button { playAll() } label: {
                Image(systemName: "play.fill").font(.system(size: 30, weight: .semibold)).frame(width: 76, height: 76)
            }
            .buttonStyle(RoundStyle(selected: true))
            .disabled(owned?.isEmpty ?? true)
            .accessibilityLabel("Lecture")
            Text(artist.name).font(.system(size: 80, weight: .bold)).oneLine()
            Spacer()
            // Le cœur suit l'artiste : pas de « ••• », pas de libellé.
            Button { toggleFollow() } label: {
                Image(systemName: followed ? "heart.fill" : "heart").font(.system(size: 26, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 70, height: 70)
            }
            .buttonStyle(RoundStyle())
            .accessibilityLabel(followed ? "Ne plus suivre" : "Suivre")
        }
        .padding(.horizontal, Self.margin)
        .padding(.bottom, 24)
        .focusSection()
    }

    // MARK: Rayons

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 34, weight: .semibold)).foregroundStyle(.secondary)
    }

    /// La dernière sortie, puis le classement des morceaux sur deux rangées. Les titres n'arrivent
    /// qu'en descendant, comme dans Musique.
    private var firstRow: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Self.gap) {
                // Sa place est tenue dès le départ : arrivée après les morceaux, elle décalerait la rangée.
                if discography == nil || latest != nil {
                    VStack(alignment: .leading, spacing: 18) {
                        if scrolled { title("Dernière sortie") }
                        if let latest {
                            NavigationLink(value: latest.album(by: artist)) { LatestCard(release: latest, artist: artist) }
                                .buttonStyle(CardStyle())
                        } else {
                            RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08)).frame(width: 560, height: 266)
                        }
                    }
                }
                if let topSongs, !topSongs.isEmpty {
                    VStack(alignment: .leading, spacing: 18) {
                        if scrolled { title("Classement des morceaux") }
                        LazyHGrid(rows: [GridItem(.fixed(114), spacing: 38), GridItem(.fixed(114))], spacing: Self.gap) {
                            ForEach(Array(topSongs.prefix(20).enumerated()), id: \.offset) { _, song in
                                Button { open(song) } label: { SongCard(song: song) }
                                    .buttonStyle(CardStyle())
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Self.margin)
        }
        .scrollClipDisabled()
        .scrollIndicators(.never)
        .focusSection()
    }

    /// Les plus écoutés de ses albums, en grand.
    @ViewBuilder
    private func essentials(_ discography: Discography) -> some View {
        let keys = topAlbums.prefix(6).map { Discography.titleKey($0.title) }
        let picks = keys.compactMap { key in discography.albums.first { Discography.titleKey($0.title ?? "") == key } }
        if !picks.isEmpty {
            shelf("Albums indispensables", picks, side: 560)
        }
    }

    @ViewBuilder
    private func releases(_ name: String, _ items: [Release]) -> some View {
        if !items.isEmpty { shelf(name, items, side: 320) }
    }

    private func shelf(_ name: String, _ items: [Release], side: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            title(name).padding(.horizontal, Self.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Self.gap) {
                    ForEach(items, id: \.id) { release in
                        NavigationLink(value: release.album(by: artist)) {
                            CoverCard(cover: release.album(by: artist).cover, side: side,
                                      title: release.title ?? "", subtitle: release.year.map(String.init))
                        }
                        .buttonStyle(CardStyle(lift: false))
                    }
                }
                .padding(.horizontal, Self.margin)
            }
            .scrollClipDisabled()
            .scrollIndicators(.never)
        }
        .focusSection()
    }

    @ViewBuilder
    private var playlist: some View {
        if let owned, owned.count >= 3 {
            VStack(alignment: .leading, spacing: 18) {
                title("Playlists de l'artiste")
                NavigationLink(value: Route("this-is-\(artist.id)") {
                    ThisIsView(artist: artist, image: image ?? "", tracks: owned)
                }) {
                    CoverCard(cover: nil, side: 320, title: "This Is \(artist.name)", subtitle: "\(owned.count) incontournables") {
                        ThisIsCover(name: artist.name, image: image ?? "", side: 320)
                    }
                }
                .buttonStyle(CardStyle(lift: false))
            }
            .padding(.horizontal, Self.margin)
        }
    }

    /// La biographie sur trois lignes, « PLUS » l'ouvre en entier ; la fiche à droite.
    @ViewBuilder
    private var about: some View {
        let facts = self.facts
        if !(bio ?? "").isEmpty || !facts.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                title("À propos de : \(artist.name)")
                HStack(alignment: .top, spacing: 60) {
                    if let bio, !bio.isEmpty {
                        Button { readsBio = true } label: {
                            Text(bio).font(.system(size: 26)).lineLimit(3).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                // Comme Musique : la fin de la troisième ligne s'efface sous « PLUS ».
                                .mask {
                                    VStack(spacing: 0) {
                                        Rectangle()
                                        HStack(spacing: 0) {
                                            Rectangle()
                                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 80)
                                            Color.clear.frame(width: 80)
                                        }
                                        .frame(height: 34)
                                    }
                                }
                                .overlay(alignment: .bottomTrailing) {
                                    Text("PLUS").font(.system(size: 22, weight: .bold)).padding(.bottom, 3)
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 16)
                        }
                        .buttonStyle(CardStyle())
                        .frame(width: 1266)
                    }
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(facts, id: \.label) { fact in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fact.label.uppercased()).font(.system(size: 22)).foregroundStyle(.secondary)
                                Text(fact.value).font(.system(size: 28))
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Self.margin)
            .focusSection()
        }
    }

    private var facts: [(label: String, value: String)] {
        let begin = info?.lifeSpan?.begin.map { String($0.prefix(4)) }
        let rows: [(String, String?)] = [
            ("De", info?.country.flatMap { Locale.current.localizedString(forRegionCode: $0) }),
            (info?.type == "Person" ? "Naissance" : "Date de formation", begin),
            ("Genre", info?.tags?.first?.capitalized),
        ]
        return rows.compactMap { label, value in value.map { (label, $0) } }
    }

    @ViewBuilder
    private var similarArtists: some View {
        if !similar.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                title("Artistes similaires").padding(.horizontal, Self.margin)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Self.gap) {
                        ForEach(similar) { other in
                            NavigationLink(value: ArtistRef(id: other.musicbrainzId, name: other.name)) {
                                VStack(spacing: 16) {
                                    Cover(path: other.imageUrl ?? DroppedNeedle.artistImage(other.musicbrainzId), size: 260, radius: 130)
                                    Caption(title: other.name, subtitle: nil).frame(width: 260)
                                }
                            }
                            .buttonStyle(CardStyle(lift: false))
                        }
                    }
                    .padding(.horizontal, Self.margin)
                }
                .scrollClipDisabled()
                .scrollIndicators(.never)
            }
            .focusSection()
        }
    }

    // MARK: Actions

    /// La sortie la plus récente, tous formats confondus.
    private var latest: Release? {
        guard let discography else { return nil }
        return (discography.albums + discography.eps + discography.singles).max { ($0.year ?? 0) < ($1.year ?? 0) }
    }

    /// Un morceau qu'on a se lit, avec les suivants du classement qu'on a ; sinon on propose de le demander.
    private func open(_ song: TopSong) {
        guard let owned else { return }
        let key = Discography.titleKey(song.title)
        if let index = owned.firstIndex(where: { Discography.titleKey($0.title) == key }) {
            player.play(owned, from: index, using: client)
        } else {
            asking = song
        }
    }

    private func playAll() {
        if let owned, !owned.isEmpty { player.play(owned, using: client) }
    }

    private func toggleFollow() {
        let wanted = !followed
        followed = wanted
        Task {
            if let status = try? await client.follow(artist.id, wanted) { followed = status.followed } else { followed = !wanted }
        }
    }

    // MARK: Chargement

    /// Chaque partie s'affiche dès qu'elle arrive.
    private func load() async {
        async let info: Void = loadInfo()
        async let rest: Void = loadRest()
        async let songs: Void = loadSongs()
        async let releases: Void = loadReleases()
        _ = await (info, rest, songs, releases)
        owned = await ownedSongs()
    }

    private func loadInfo() async {
        guard let found = try? await client.artist(artist.id) else { return }
        info = found
        followed = found.followed ?? false
    }

    private func loadRest() async {
        async let similar = try? await client.similarArtists(to: artist.id)
        async let bio = try? await client.extended(artist.id)
        async let albums = try? await client.topAlbums(of: artist.id)
        if let found = await similar { self.similar = found.similarArtists }
        if let found = await bio { self.bio = found.description }
        if let found = await albums { topAlbums = found.albums }
    }

    private func loadSongs() async {
        if let found = try? await client.topSongs(of: artist.id) { topSongs = found.songs }
    }

    private func loadReleases() async {
        if let found = try? await client.releases(of: artist.id) { discography = Discography(found) }
    }

    /// Ses morceaux phares qu'on a en local, une fois chacun, dans l'ordre du classement.
    private func ownedSongs() async -> [Track] {
        guard let topSongs, let discography else { return [] }
        let releases = (discography.albums + discography.eps + discography.singles).filter { $0.inLibrary == true }
        var local: [Track] = []
        for release in releases.prefix(12) {
            let album = release.album(by: artist)
            if let tracks = try? await client.tracks(of: album.musicbrainzId) { local += tracks.map { $0.track(in: album) } }
        }
        var seen = Set<String>()
        return topSongs.compactMap { song in
            let key = Discography.titleKey(song.title)
            guard !seen.contains(key), let track = local.first(where: { Discography.titleKey($0.title) == key }) else { return nil }
            seen.insert(key)
            return track
        }
    }
}

// MARK: Cartes

/// Les cartes de Musique : grandissent un peu au focus ; `lift` : voile clair derrière (les cartes à
/// fond), sinon seule l'ombre.
private struct CardStyle: ButtonStyle {
    var lift = true

    func makeBody(configuration: Configuration) -> some View {
        Body(label: configuration.label, pressed: configuration.isPressed, lift: lift)
    }

    private struct Body<Label: View>: View {
        let label: Label
        let pressed: Bool
        let lift: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .background {
                    if lift { RoundedRectangle(cornerRadius: 14).fill(.white.opacity(focused ? 0.32 : 0.12)) }
                }
                .clipShape(lift ? AnyShape(RoundedRectangle(cornerRadius: 14)) : AnyShape(Rectangle().inset(by: -400)))
                .scaleEffect(pressed ? 0.98 : focused ? 1.06 : 1)
                .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 20, y: 12)
                .animation(.easeOut(duration: 0.18), value: focused)
        }
    }
}

/// Un titre et une ligne sous une pochette, centrés ; plus clairs au focus.
private struct Caption: View {
    let title: String
    let subtitle: String?
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: 26)).foregroundStyle(focused ? .primary : .secondary).oneLine()
            if let subtitle { Text(subtitle).font(.system(size: 26)).foregroundStyle(.tertiary).oneLine() }
        }
    }
}

/// Une pochette (ou une image donnée) et sa légende centrée.
private struct CoverCard<Art: View>: View {
    let cover: String?
    let side: CGFloat
    let title: String
    let subtitle: String?
    let art: Art

    init(cover: String?, side: CGFloat, title: String, subtitle: String?, @ViewBuilder art: () -> Art = { EmptyView() }) {
        self.cover = cover
        self.side = side
        self.title = title
        self.subtitle = subtitle
        self.art = art()
    }

    var body: some View {
        VStack(spacing: 16) {
            Group {
                if Art.self == EmptyView.self { Cover(path: cover, size: side, radius: 14) } else { art }
            }
            .frame(width: side, height: side)
            .clipShape(.rect(cornerRadius: 14))
            Caption(title: title, subtitle: subtitle).frame(width: side)
        }
    }
}

/// La dernière sortie : la pochette à gauche, l'année, le titre et le type à droite.
private struct LatestCard: View {
    let release: Release
    let artist: ArtistRef

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            Cover(path: release.album(by: artist).cover, size: 266, radius: 0)
            VStack(alignment: .leading, spacing: 4) {
                if let year = release.year { Text(String(year)).font(.system(size: 24)).foregroundStyle(.secondary) }
                Text(release.title ?? "").font(.system(size: 29, weight: .medium)).lineLimit(2)
                Text(kind).font(.system(size: 26)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 560, height: 266)
    }

    private var kind: String {
        switch release.type?.lowercased() { case "single": "Single"; case "ep": "EP"; default: "Album" }
    }
}

/// Un morceau du classement : sa pochette carrée, le titre, l'album.
private struct SongCard: View {
    let song: TopSong

    var body: some View {
        HStack(spacing: 14) {
            Cover(path: DroppedNeedle.cover(nil, album: song.releaseGroupMbid), size: 114, radius: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.system(size: 28, weight: .medium)).oneLine()
                if let release = song.releaseName { Text(release).font(.system(size: 26)).foregroundStyle(.secondary).oneLine() }
            }
            Spacer(minLength: 12)
        }
        .frame(width: 560, height: 114)
    }
}

// MARK: Demander

/// Le panneau du bas, comme « Infos » d'À l'écoute : un morceau qu'on n'a pas, et de quoi le demander.
private struct RequestPanel: View {
    let song: TopSong
    let artist: ArtistRef
    let close: () -> Void

    @Environment(\.client) private var client
    @State private var state = State.idle

    private enum State { case idle, sending, sent, failed }

    var body: some View {
        TVPanel(cover: DroppedNeedle.cover(nil, album: song.releaseGroupMbid), title: song.title,
                subtitle: [artist.name, song.releaseName].compactMap(\.self).joined(separator: " – "),
                detail: detail) {
            if let recording = song.recordingMbid {
                Button { send(recording) } label: {
                    PanelLabel(state == .sent ? "Demandé" : "Demander", state == .sent ? "checkmark" : "plus")
                }
                .panelButton(first: true)
                .disabled(state == .sending || state == .sent)
            }
            if let album = song.releaseGroupMbid {
                NavigationLink(value: LocalAlbum(musicbrainzId: album, name: song.releaseName ?? song.title, artistName: artist.name,
                                                 artistMbid: artist.id, year: nil, trackCount: nil, primaryFormat: nil,
                                                 coverUrl: nil, releaseGroupMbid: album)) {
                    PanelLabel("Voir l'album", "music.note.square.stack")
                }
                .panelButton(first: song.recordingMbid == nil)
                .simultaneousGesture(TapGesture().onEnded(close))
            }
        }
    }

    private var detail: String {
        switch state {
        case .idle: "Pas encore dans tes bacs"
        case .sending: "Demande en cours…"
        case .sent: "Demandé : il arrivera dans tes bacs"
        case .failed: "La demande n'est pas passée, réessaie"
        }
    }

    private func send(_ recording: String) {
        state = .sending
        let request = TrackRequest(artistName: artist.name, trackTitle: song.title, albumTitle: song.releaseName,
                                   durationSeconds: nil, releaseGroupMbid: song.releaseGroupMbid,
                                   artistMbid: artist.id, releaseId: song.originalReleaseMbid)
        Task { state = (try? await client.requestTrack(recording, request)) == nil ? .failed : .sent }
    }
}

/// La biographie entière, comme « PLUS » dans Musique ; chaque paragraphe prend le focus pour défiler.
private struct BioView: View {
    let name: String
    let text: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(name).font(.system(size: 46, weight: .bold))
                ForEach(Array(text.split(separator: "\n", omittingEmptySubsequences: true).enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph).font(.system(size: 28)).focusable()
                }
            }
            .frame(width: 1100, alignment: .leading)
            .padding(.vertical, 80)
            .frame(maxWidth: .infinity)
        }
        .background(.ultraThinMaterial)
    }
}
