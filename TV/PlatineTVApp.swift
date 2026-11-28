import SwiftUI

/// Platine sur Apple TV : les mêmes disques, le même lecteur, une interface à
/// la télécommande — des rayons de pochettes et la platine en grand.
@main
struct PlatineTVApp: App {
    init() {
        URLProtocol.registerClass(DemoServer.self)
        if let client = Session.shared.client { Player.shared.connect(client) }
        // Les pages de l'iPhone à l'échelle de la télé.
        Font.displayScale = TV.scale
    }

    var body: some Scene {
        WindowGroup {
            TVRoot()
        }
    }
}

/// Le contenu de la fenêtre, à part : voir `RootView` dans l'app iPhone.
private struct TVRoot: View {
    @State private var session = Session.shared
    @State private var player = Player.shared
    @State private var tab = TVTab.debugStart ?? .home
    @State private var unseen = 0

    var body: some View {
        Group {
            if let client = session.client, !TVTab.debugLogin {
                // Rangé comme Projecteur : le compte en tête, les pages, la discothèque, puis le pied
                // de la barre latérale de l'iPad et du Mac. Les pages sont celles de l'iPhone.
                TabView(selection: $tab) {
                    Tab(session.user?.displayName ?? "Profils", systemImage: "person.crop.circle", value: .account) { ProfilePicker { tab = .home }.debugFold() }
                    Tab(value: TVTab.search, role: .search) { SearchView().debugFold() }
                    Tab("Accueil", systemImage: "house", value: .home) { home.debugFold() }
                    Tab("Découvrir", systemImage: "sparkles", value: .discover) { HomeView(page: .discover).debugFold() }
                    Tab("À l'écoute", systemImage: "opticaldisc", value: .nowPlaying) { TVNowPlaying().debugFold() }
                    // Sans Morceaux : la barre tient sans défiler (les plages sont dans les albums et la recherche).
                    TabSection("Discothèque") {
                        Tab("Artistes", systemImage: "music.microphone", value: TVTab.artists) { stacked { ArtistsView() } }
                        Tab("Albums", systemImage: "square.stack", value: TVTab.albums) { stacked { AlbumsView() } }
                        Tab("Playlists", systemImage: "music.note.list", value: TVTab.playlists) { stacked { PlaylistsView() } }
                    }
                    // Le pied, détaché par une section sans titre (tvOS ne dessine pas de trait).
                    TabSection("") {
                        Tab(unseen > 0 ? "Suivis · \(unseen)" : "Suivis", systemImage: "heart", value: TVTab.following) { stacked { FollowingView() } }
                        Tab("Demandes", systemImage: "tray.and.arrow.down", value: TVTab.requests) { stacked { RequestsView() } }
                        // Les réglages du compte, comme dans Projecteur ; le nom en tête change d'utilisateur.
                        Tab("Réglages", systemImage: "gearshape", value: TVTab.settings) { SettingsView().debugFold() }
                    }
                }
                .tabViewStyle(.sidebarAdaptable)
                .environment(\.client, client)
                // Un disque posé, d'où qu'il vienne : la platine en grand.
                .onChange(of: player.queue.first?.id) { _, first in if first != nil { tab = .nowPlaying } }
                .task(id: client.token) {
                    player.connect(client)
                    await session.refreshUser()
                    unseen = (try? await client.unseenReleases().count) ?? 0
                }
            } else {
                TVLoginView()
            }
        }
        .environment(session)
        .environment(player)
        #if DEBUG
        // `-platineDemo YES` : connecté au mode démo intégré, pour les captures.
        .task {
            guard session.client == nil, UserDefaults.standard.bool(forKey: "platineDemo") else { return }
            session.server = "demo"
            try? await session.login(username: "demo", password: "demo")
        }
        #endif
        .onPlayPauseCommand { player.toggle() }
        // Pas de teinte globale : elle colorerait le texte des lignes, illisible sur le blanc du focus.
        .preferredColorScheme(.dark)
    }

    /// `-platineScreen album-local` : un écran de l'iPhone à la place de l'accueil, pour les captures.
    @ViewBuilder private var home: some View {
        #if DEBUG
        if let screen = DebugScreen.name { DebugScreen.view(screen) } else { HomeView() }
        #else
        HomeView()
        #endif
    }

    private func stacked(@ViewBuilder _ content: () -> some View) -> some View {
        NavigationStack { content().platineDestinations() }.debugFold()
    }
}

extension View {
    func debugFold() -> some View {
        #if DEBUG
        modifier(DebugFold())
        #else
        self
        #endif
    }
}

enum TVTab: String, Hashable { case account, search, home, discover, nowPlaying, artists, albums, tracks, playlists, following, requests, settings }

extension TVTab {
    /// `-platineTab library` : l'onglet de départ, pour les captures. Absent des builds Release.
    /// `-platineLogin YES` : l'écran de connexion même connecté, pour les captures.
    static var debugLogin: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "platineLogin")
        #else
        false
        #endif
    }

    static var debugStart: TVTab? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "platineTab").flatMap(TVTab.init(rawValue:))
        #else
        nil
        #endif
    }
}

/// Qui écoute ? Les comptes enregistrés en médaillons ; en choisir un ouvre son accueil. Un de plus
/// pour en ajouter, par l'écran de connexion.
private struct ProfilePicker: View {
    let done: () -> Void
    @Environment(Session.self) private var session

    var body: some View {
        VStack(spacing: 60) {
            Text("Qui écoute ?").font(.display(27, relativeTo: .largeTitle))
            HStack(spacing: 60) {
                ForEach(session.accounts) { account in
                    Button {
                        if account != session.current { session.use(account) }
                        done()
                    } label: {
                        bubble(account.name, server: URL(string: account.server)?.host() ?? account.server,
                               current: account == session.current) {
                            Text(account.name.prefix(1).uppercased()).font(.display(36, relativeTo: .largeTitle))
                        }
                    }
                }
                Button { session.addAccount() } label: {
                    bubble("Ajouter", server: nil, current: false) { Image(systemName: "plus").font(.system(size: 60, weight: .medium)) }
                }
            }
            .buttonStyle(FocusLiftStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pageBackground()
    }

    // ponytail: les initiales, pas la photo de chaque compte (il faudrait se connecter à chacun pour la lire).
    private func bubble(_ name: String, server: String?, current: Bool, @ViewBuilder face: () -> some View) -> some View {
        VStack(spacing: 18) {
            face()
                .foregroundStyle(Color.base100)
                .frame(width: 220, height: 220)
                .background(Color.sage.gradient, in: .circle)
                .overlay(Circle().strokeBorder(.white, lineWidth: current ? 6 : 0).padding(-10))
            Text(name).font(.title3)
            if let server { Text(server).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

#if DEBUG
/// `-platineFold YES` : le focus passe dans la page et la barre latérale se replie, pour les
/// captures (le simulateur sans télécommande garde sinon le focus dans la barre).
private struct DebugFold: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottomTrailing) {
            if UserDefaults.standard.bool(forKey: "platineFold") {
                Color.clear.frame(width: 1, height: 1)
                    .focusable()
                    .focused($focused)
                    .task {
                        try? await Task.sleep(for: .seconds(2))
                        focused = true
                    }
            }
        }
    }
}
#endif
