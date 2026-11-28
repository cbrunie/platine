import Foundation
import Observation
import Security
import SwiftUI

/// La connexion au serveur : l'adresse dans les préférences, le jeton dans le
/// trousseau. `client` vaut nil tant qu'on n'est pas connecté.
@Observable
final class Session {
    /// La même session pour l'app, Siri et CarPlay.
    static let shared = Session()

    #if DEBUG
    static let defaultServer = "https://diffusion.tail1c4018.ts.net:8454"
    #else
    // ponytail: le champ Serveur s'ouvre sur « https:// », l'utilisateur complète.
    static let defaultServer = "https://"
    #endif

    private(set) var client: DroppedNeedle?
    /// Le compte connecté ; son rôle ouvre l'administration.
    private(set) var user: User?
    var server: String

    var isAdmin: Bool { user?.role == "admin" }

    /// Les comptes déjà connectés sur cet appareil, pour passer de l'un à l'autre (Apple TV).
    private(set) var accounts: [Account] = Account.saved {
        didSet { Account.saved = accounts }
    }

    /// Le compte en cours, parmi `accounts`. Son serveur est celui du client : `server` est le champ
    /// des réglages, celui du prochain compte ajouté.
    var current: Account? {
        user.map { Account(server: client?.server.absoluteString ?? server, userID: $0.id, name: $0.displayName) }
    }

    /// Oublie un compte enregistré ; le compte en cours se déconnecte.
    func remove(_ account: Account) {
        if account == current { return logout() }
        Keychain.save(nil, for: account.id)
        accounts.removeAll { $0 == account }
    }

    init() {
        #if DEBUG
        // Pour les tests sur simulateur : un jeton déposé dans Documents/token-import est
        // rangé dans le trousseau puis effacé, sans passer par la saisie au clavier.
        let drop = URL.documentsDirectory.appending(path: "token-import")
        if let token = try? String(contentsOf: drop, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           !token.isEmpty {
            Keychain.token = token
            try? FileManager.default.removeItem(at: drop)
        }
        #endif
        server = UserDefaults.standard.string(forKey: "server") ?? Self.defaultServer
        if let url = URL(string: server), let token = Keychain.token {
            client = DroppedNeedle(server: url, token: token)
        }
    }

    func login(username: String, password: String) async throws {
        let text = server.trimmingCharacters(in: .whitespaces)
        guard let url = text.lowercased() == "demo" ? Demo.server : URL(string: text) else {
            throw URLError(.badURL)
        }
        let auth = try await DroppedNeedle(server: url).login(username: username, password: password)
        guard let token = auth.token else { throw DroppedNeedle.Failure.status(0, "Le serveur n'a pas renvoyé de jeton.") }
        UserDefaults.standard.set(url.absoluteString, forKey: "server")
        Keychain.token = token
        client = DroppedNeedle(server: url, token: token)
        user = auth.user
        remember()
    }

    func refreshUser() async {
        if let me = try? await client?.me() { user = me }
        remember()
    }

    /// Le compte en cours rejoint la liste, avec son jeton, pour y revenir sans mot de passe.
    private func remember() {
        guard let account = current, let token = Keychain.token else { return }
        Keychain.save(token, for: account.id)
        if let index = accounts.firstIndex(of: account) { accounts[index] = account } else { accounts.append(account) }
    }

    /// Passe sur un autre compte enregistré. Ses caches ne doivent pas se mêler à ceux du précédent.
    func use(_ account: Account) {
        guard let token = Keychain.load(account.id), let url = URL(string: account.server) else { return }
        clearCaches()
        server = account.server
        UserDefaults.standard.set(account.server, forKey: "server")
        Keychain.token = token
        user = nil
        client = DroppedNeedle(server: url, token: token)
    }

    /// Le compte quitté pour en ajouter un : « Annuler » y revient.
    private(set) var previous: Account?

    func cancelAdding() {
        if let previous { use(previous) }
        previous = nil
    }

    /// Ajouter un compte : l'écran de connexion, les comptes enregistrés restent.
    func addAccount() {
        previous = current
        clearCaches()
        client = nil
        user = nil
    }

    /// Oublie le compte en cours ; s'il en reste un autre, on passe dessus.
    func logout() {
        if let account = current {
            Keychain.save(nil, for: account.id)
            accounts.removeAll { $0 == account }
        }
        Keychain.token = nil
        clearCaches()
        client = nil
        user = nil
        if let next = accounts.first { use(next) }
    }

    private func clearCaches() {
        try? FileManager.default.removeItem(at: DroppedNeedle.discoverCache)
        try? FileManager.default.removeItem(at: Cover.folder)
        try? FileManager.default.removeItem(at: DroppedNeedle.responses)
        // Ses recherches ne doivent pas rester pour le compte suivant.
        UserDefaults.standard.removeObject(forKey: "searchHistory")
        UserDefaults.standard.removeObject(forKey: "listenCounts")
    }
}

/// Un compte enregistré : son serveur et qui. Le jeton est dans le trousseau, sous `id`.
struct Account: Codable, Hashable, Identifiable {
    let server: String
    let userID: String
    var name: String

    var id: String { server + "|" + userID }
    static func == (a: Account, b: Account) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static var saved: [Account] {
        get { UserDefaults.standard.data(forKey: "accounts").flatMap { try? JSONDecoder().decode([Account].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "accounts") }
    }
}

/// Le jeton de DroppedNeedle, seul secret de l'app.
enum Keychain {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "fr.cbrunie.platine",
        kSecAttrAccount: "droppedneedle-token",
    ]

    static var token: String? {
        get {
            var result: AnyObject?
            var lookup = query
            lookup[kSecReturnData] = true
            guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
                  let data = result as? Data
            else { return fallback }
            return String(decoding: data, as: UTF8.self)
        }
        set {
            SecItemDelete(query as CFDictionary)
            fallback = nil
            guard let newValue else { return }
            var item = query
            item[kSecValueData] = Data(newValue.utf8)
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            if SecItemAdd(item as CFDictionary, nil) == errSecMissingEntitlement { fallback = newValue }
        }
    }

    /// Le jeton d'un compte enregistré.
    static func load(_ account: String) -> String? {
        var lookup = query
        lookup[kSecAttrAccount] = "droppedneedle-token-" + account
        lookup[kSecReturnData] = true
        var result: AnyObject?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ token: String?, for account: String) {
        var item = query
        item[kSecAttrAccount] = "droppedneedle-token-" + account
        SecItemDelete(item as CFDictionary)
        guard let token else { return }
        item[kSecValueData] = Data(token.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    #if DEBUG && targetEnvironment(macCatalyst)
    /// ponytail: une app Mac signée sans équipe Apple n'a pas droit au trousseau (-34018). En debug
    /// seulement, le jeton va alors dans un fichier lisible par le seul utilisateur. Disparaît dès
    /// qu'une équipe signe l'app : le trousseau accepte, et le fichier n'est plus jamais écrit.
    private static var fallback: String? {
        get { try? String(contentsOf: file, encoding: .utf8) }
        set {
            guard let newValue else { try? FileManager.default.removeItem(at: file); return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: file.path, contents: Data(newValue.utf8), attributes: [.posixPermissions: 0o600])
        }
    }

    private static let file = URL.applicationSupportDirectory.appending(path: "Platine/token")
    #else
    private static var fallback: String? { get { nil } set {} }
    #endif
}

extension EnvironmentValues {
    /// Le client connecté, pour les vues qui suivent la connexion.
    @Entry var client = DroppedNeedle(server: URL(string: Session.defaultServer)!)
}
