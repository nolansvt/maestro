import Crypto
import Foundation
import NIOSSH

/// Un serveur enregistré. Le mot de passe et la clé vivent dans le trousseau, jamais ici.
public struct SSHServer: Codable, Hashable, Identifiable, Sendable {
    public enum Method: String, Codable, CaseIterable, Sendable { case password, key }

    public struct Shortcut: Codable, Hashable, Identifiable, Sendable {
        public var id = UUID()
        public var name: String
        public var command: String
        public init(name: String, command: String) { self.name = name; self.command = command }
    }

    public var id = UUID()
    public var name: String
    public var host: String
    public var port: Int
    public var user: String
    public var method: Method
    public var shortcuts: [Shortcut]
    /// Empreinte acceptée à la première connexion : une autre fait refuser le serveur.
    public var fingerprint: String?

    public init(name: String = "", host: String = "", port: Int = 22, user: String = "root", method: Method = .password,
                shortcuts: [Shortcut] = [], fingerprint: String? = nil) {
        self.name = name; self.host = host; self.port = port; self.user = user
        self.method = method; self.shortcuts = shortcuts; self.fingerprint = fingerprint
    }

    public var isComplete: Bool {
        !host.isEmpty && !user.isEmpty && (1...65535).contains(port)
            && !(host + user).contains { $0.isWhitespace || $0.isNewline || $0 == "/" || $0 == "@" }
    }

    public var title: String { name.isEmpty ? host : name }
    public var address: String { "\(user)@\(host)\(port == 22 ? "" : ":\(port)")" }
}

/// Clé Ed25519 créée sur l'iPhone ; seule sa partie publique en sort.
public struct SSHKey: Sendable {
    let key: Curve25519.Signing.PrivateKey

    public init() { key = Curve25519.Signing.PrivateKey() }

    /// Relit la clé gardée dans le trousseau.
    public init?(stored: String) {
        guard let data = Data(base64Encoded: stored), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) else { return nil }
        self.key = key
    }

    public var stored: String { key.rawRepresentation.base64EncodedString() }

    /// Ligne à ajouter dans `~/.ssh/authorized_keys` sur le serveur.
    public var authorizedKey: String {
        String(openSSHPublicKey: NIOSSHPrivateKey(ed25519Key: key).publicKey) + " maestro-iphone"
    }
}

public enum SSHCredential: Sendable {
    case password(String)
    case key(SSHKey)
}

public enum SSHError: LocalizedError, Equatable, Sendable {
    /// Première connexion : l'utilisateur doit accepter cette empreinte.
    case unknownHost(fingerprint: String)
    case changedHost(fingerprint: String)
    case refused
    case unreachable
    case closed

    public var errorDescription: String? {
        switch self {
        case .unknownHost: "Serveur inconnu : vérifie son empreinte avant de continuer."
        case .changedHost: "L'identité du serveur a changé depuis la dernière connexion. S'il a été réinstallé, oublie son empreinte dans sa fiche. Sinon, ne te connecte pas."
        case .refused: "Connexion refusée par le serveur : vérifie l'utilisateur et le mot de passe, ou que ta clé publique y est bien installée."
        case .unreachable: "Serveur injoignable : vérifie l'adresse, le port et le pare-feu."
        case .closed: "La connexion s'est interrompue."
        }
    }
}

extension NIOSSHPublicKey {
    /// Même écriture que `ssh-keygen -lf` : « SHA256:… ».
    var fingerprint: String {
        let parts = String(openSSHPublicKey: self).split(separator: " ")
        let blob = parts.count > 1 ? Data(base64Encoded: String(parts[1])) ?? Data() : Data()
        return "SHA256:" + Data(SHA256.hash(data: blob)).base64EncodedString().replacingOccurrences(of: "=", with: "")
    }
}
