import Foundation
import LocalAuthentication

/// Face ID, Touch ID ou le code de l'iPhone, avant tout accès à un serveur.
enum Verrou {
    struct Refus: LocalizedError {
        var errorDescription: String? { "Identité non confirmée : le serveur n'a pas été contacté." }
    }

    static func ouvrir(_ raison: String) async throws {
        do {
            guard try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: raison) else { throw Refus() }
        } catch let erreur as LAError where erreur.code == .passcodeNotSet {
            // Un iPhone sans code n'a rien à demander, et retirer le code exige de le connaître.
            return
        } catch {
            throw Refus()
        }
    }
}
