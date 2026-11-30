import SwiftUI

/// Les pages de la discothèque sur Apple TV, comme les Films de Projecteur : les filtres en liste
/// étroite à gauche, la grille de Coulisse sur le reste. Albums, artistes et playlists passent tous
/// par ici : la même barre, au point près.
// ponytail: le pendant de `FilterPage` de Projecteur ; à monter dans Coulisse si une troisième page le veut.
struct TVFilterPage<Filters: View, Content: View>: View {
    @ViewBuilder var filters: Filters
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            List { filters }.filterList()
            content.padding(.leading, -20)
        }
    }
}

/// Un filtre de la barre : son icône, son nom, une coche quand il est choisi.
struct TVFilter: View {
    let title: String
    let symbol: String
    let on: Bool
    let action: () -> Void

    init(_ title: String, _ symbol: String, on: Bool, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.on = on
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            FilterRow(title: title, symbol: symbol) {
                if on { Image(systemName: "checkmark").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// Le titre d'un groupe de filtres (« Genres »), aligné comme dans Projecteur.
struct TVFilterHeader: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.display(20, relativeTo: .title3)).foregroundStyle(.secondary)
            .textCase(nil)
            .padding(.top, 20).padding(.bottom, 6).padding(.leading, -11)
    }
}

enum MusicGenre {
    /// Une icône par genre (tags MusicBrainz et Last.fm) ; une note sinon.
    static func symbol(_ genre: String) -> String {
        let name = genre.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let table: [(String, String)] = [
            ("hip hop", "mic"), ("hip-hop", "mic"), ("rap", "mic"),
            ("metal", "bolt"), ("punk", "flame"), ("rock", "guitars"),
            ("electro", "waveform"), ("techno", "waveform"), ("house", "waveform"), ("dance", "figure.dance"),
            ("ambient", "cloud"), ("jazz", "music.quarternote.3"), ("blues", "music.quarternote.3"),
            ("classical", "building.columns"), ("classique", "building.columns"), ("opera", "theatermasks"),
            ("soul", "heart"), ("r&b", "heart"), ("funk", "sparkles"), ("disco", "sparkles"),
            ("reggae", "sun.max"), ("folk", "leaf"), ("country", "sun.dust"), ("pop", "star"),
            ("soundtrack", "film"), ("musical", "theatermasks"), ("chanson", "music.mic"), ("indie", "headphones"),
            ("alternative", "headphones"), ("latin", "sun.max"), ("world", "globe"),
        ]
        return table.first { name.contains($0.0) }?.1 ?? "music.note"
    }
}
