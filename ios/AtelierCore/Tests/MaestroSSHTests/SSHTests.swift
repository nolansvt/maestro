import Crypto
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import Testing
@testable import MaestroSSH

/// Vrai serveur SSH en mémoire : accepte un mot de passe ou une clé, annonce la taille du terminal et répète ce qu'il reçoit.
private final class TestServer {
    let channel: Channel
    let fingerprint: String
    var port: Int { channel.localAddress?.port ?? 0 }

    init(password: String = "bon", key: SSHKey = SSHKey()) async throws {
        let hostKey = NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey())
        fingerprint = hostKey.publicKey.fingerprint
        let accepted = NIOSSHPrivateKey(ed25519Key: key.key).publicKey
        channel = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton).childChannelInitializer { channel in
            channel.eventLoop.makeCompletedFuture {
                let role = SSHServerConfiguration(hostKeys: [hostKey], userAuthDelegate: Gate(password: password, key: accepted))
                try channel.pipeline.syncOperations.addHandler(NIOSSHHandler(role: .server(role), allocator: channel.allocator) { child, _ in
                    child.eventLoop.makeCompletedFuture { try child.pipeline.syncOperations.addHandler(Echo()) }
                })
            }
        }.bind(host: "127.0.0.1", port: 0).get()
    }

    private struct Gate: NIOSSHServerUserAuthenticationDelegate {
        let password: String, key: NIOSSHPublicKey
        var supportedAuthenticationMethods: NIOSSHAvailableUserAuthenticationMethods { [.password, .publicKey] }
        func requestReceived(request: NIOSSHUserAuthenticationRequest, responsePromise: EventLoopPromise<NIOSSHUserAuthenticationOutcome>) {
            let ok = switch request.request {
            case .password(let p): p.password == password && request.username == "root"
            case .publicKey(let k): k.publicKey == key
            default: false
            }
            responsePromise.succeed(ok ? .success : .failure)
        }
    }

    private final class Echo: ChannelInboundHandler {
        typealias InboundIn = SSHChannelData
        private func say(_ text: String, _ context: ChannelHandlerContext) {
            context.channel.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(string: text))), promise: nil)
        }
        func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
            switch event {
            case let e as SSHChannelRequestEvent.PseudoTerminalRequest:
                context.triggerUserOutboundEvent(ChannelSuccessEvent(), promise: nil)
                say("[\(e.term) \(e.terminalCharacterWidth)x\(e.terminalRowHeight)]", context)
            case is SSHChannelRequestEvent.ShellRequest: context.triggerUserOutboundEvent(ChannelSuccessEvent(), promise: nil)
            // Répète la commande, puis finit avec le code qui suit « exit ».
            case let e as SSHChannelRequestEvent.ExecRequest:
                context.triggerUserOutboundEvent(ChannelSuccessEvent(), promise: nil)
                say(e.command, context)
                if let code = e.command.split(separator: " ").last.flatMap({ Int($0) }) {
                    context.triggerUserOutboundEvent(SSHChannelRequestEvent.ExitStatus(exitStatus: code), promise: nil)
                }
                context.close(promise: nil)
            case let e as SSHChannelRequestEvent.WindowChangeRequest: say("[\(e.terminalCharacterWidth)x\(e.terminalRowHeight)]", context)
            default: break
            }
        }
        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            guard case .byteBuffer(let b) = unwrapInboundIn(data).data else { return }
            let text = String(buffer: b)
            if text == "exit\n" { context.close(promise: nil) } else { say(text, context) }
        }
    }
}

@Suite("Connexion SSH", .timeLimit(.minutes(1))) struct SSHTests {
    private func fiche(_ s: TestServer, trusted: Bool = true) -> SSHServer {
        SSHServer(host: "127.0.0.1", port: s.port, user: "root", fingerprint: trusted ? s.fingerprint : nil)
    }

    private func open(_ s: SSHServer, _ c: SSHCredential) async throws -> SSHSession {
        try await SSHSession.open(s, credential: c, columns: 80, rows: 24)
    }

    /// Lit jusqu'à trouver `texte` ; rend tout ce qui a été lu.
    private func lire(_ session: SSHSession, jusqua texte: String) async -> String {
        var lu = ""
        for await bytes in session.output {
            lu += String(decoding: bytes, as: UTF8.self)
            if lu.contains(texte) { break }
        }
        return lu
    }

    @Test func terminalParMotDePasse() async throws {
        let session = try await open(fiche(try await TestServer()), .password("bon"))
        session.send(Array("ls -la\n".utf8))
        let lu = await lire(session, jusqua: "ls -la")
        #expect(lu.contains("[xterm-256color 80x24]"))
        session.close()
    }

    @Test func terminalParCle() async throws {
        let cle = SSHKey()
        let session = try await open(fiche(try await TestServer(key: cle)), .key(cle))
        session.resize(columns: 50, rows: 30)
        #expect(await lire(session, jusqua: "50x30").contains("[50x30]"))
        session.close()
    }

    @Test func mauvaisMotDePasseRefuse() async throws {
        let s = fiche(try await TestServer())
        await #expect(throws: SSHError.refused) { try await open(s, .password("faux")) }
    }

    @Test func mauvaiseCleRefusee() async throws {
        let s = fiche(try await TestServer())
        await #expect(throws: SSHError.refused) { try await open(s, .key(SSHKey())) }
    }

    /// Même avec le bon mot de passe : rien n'est envoyé à un serveur non vérifié.
    @Test func serveurInconnuDemandeUneConfirmation() async throws {
        let serveur = try await TestServer()
        await #expect(throws: SSHError.unknownHost(fingerprint: serveur.fingerprint)) { try await open(fiche(serveur, trusted: false), .password("bon")) }
    }

    @Test func serveurDontLIdentiteAChangeRefuse() async throws {
        let serveur = try await TestServer()
        var s = fiche(serveur)
        s.fingerprint = "SHA256:ancienne"
        await #expect(throws: SSHError.changedHost(fingerprint: serveur.fingerprint)) { try await open(s, .password("bon")) }
    }

    @Test func serveurInjoignable() async throws {
        let serveur = try await TestServer()
        let s = fiche(serveur)
        try await serveur.channel.close()
        await #expect(throws: SSHError.unreachable) { try await open(s, .password("bon")) }
    }

    @Test func finDuShellTermineLaLecture() async throws {
        let session = try await open(fiche(try await TestServer()), .password("bon"))
        session.send(Array("exit\n".utf8))
        for await _ in session.output {}
    }

    // MARK: Commandes

    @Test(arguments: [0, 3]) func commandeRendSonCode(code: Int) async throws {
        let session = try await SSHSession.open(fiche(try await TestServer()), credential: .password("bon"), command: "exit \(code)", columns: 80, rows: 24)
        var lu = ""
        for await b in session.output { lu += String(decoding: b, as: UTF8.self) }
        #expect(lu.contains("exit \(code)"))
        #expect(session.exitStatus == code)
    }

    /// Une coupure ne doit jamais passer pour une réussite.
    @Test func commandeCoupeeSansCode() async throws {
        let session = try await SSHSession.open(fiche(try await TestServer()), credential: .password("bon"), command: "coupure", columns: 80, rows: 24)
        for await _ in session.output {}
        #expect(session.exitStatus == nil)
    }

    /// Passe le script au vrai `sh` : c'est lui qui juge les guillemets, le dossier et l'arrêt à la première erreur.
    private func executer(_ script: String) throws -> (sortie: String, code: Int32) {
        let p = Process(), tube = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script]
        p.standardOutput = tube
        p.standardError = Pipe()
        try p.run()
        let data = tube.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), p.terminationStatus)
    }

    @Test func scriptDansLeDossierDuProjet() throws {
        let dossier = FileManager.default.temporaryDirectory.appending(path: "l'app \(UUID())")
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dossier) }
        let r = try executer(ProjectCommands(folder: dossier.path).script("basename \"$PWD\"\necho 'c''est bon'"))
        #expect(r.sortie == "\(dossier.lastPathComponent)\ncest bon")
        #expect(r.code == 0)
    }

    @Test func scriptArreteALaPremiereErreur() throws {
        let r = try executer(ProjectCommands().script("echo un\nfalse\necho deux"))
        #expect(r.sortie == "un")
        #expect(r.code != 0)
    }

    @Test func scriptSansDossierValideNeLanceRien() throws {
        let r = try executer(ProjectCommands(folder: "/dossier/absent").script("echo lancé"))
        #expect(r.sortie.isEmpty)
        #expect(r.code != 0)
    }

    @Test func scriptDepuisLeDossierPersonnel() throws {
        #expect(try executer(ProjectCommands(folder: "~").script("[ \"$PWD\" = \"$(cd ~ && pwd)\" ] && echo oui")).sortie == "oui")
        #expect(ProjectCommands(folder: "~/mon site").script("ls").contains("$HOME"))
    }

    /// iOS transforme les guillemets et les doubles tirets pendant la frappe.
    @Test func ponctuationDuClavierRedressee() {
        #expect("git commit -m «\u{a0}ok\u{a0}»".shellPunctuation == "git commit -m \"ok\"")
        #expect("git pull —ff-only".shellPunctuation == "git pull --ff-only")
        #expect("echo “a” ‘b’".shellPunctuation == "echo \"a\" 'b'")
        #expect("echo été".shellPunctuation == "echo été")
    }

    // MARK: Clé et fiche

    @Test func cleRelueDepuisLeTrousseau() throws {
        let cle = SSHKey()
        let relue = try #require(SSHKey(stored: cle.stored))
        #expect(relue.authorizedKey == cle.authorizedKey)
        #expect(cle.authorizedKey.hasPrefix("ssh-ed25519 "))
        #expect(!cle.authorizedKey.contains(cle.stored))
        #expect(SSHKey(stored: "abîmée") == nil)
    }

    @Test func ficheComplete() {
        #expect(SSHServer(host: "vps.exemple.fr").isComplete)
        #expect(SSHServer(host: "2001:db8::1").isComplete)
        #expect(!SSHServer(host: "").isComplete)
        #expect(!SSHServer(host: "un hôte").isComplete)
        #expect(!SSHServer(host: "root@vps").isComplete)
        #expect(!SSHServer(host: "vps", port: 0).isComplete)
        #expect(SSHServer(host: "vps", port: 2222, user: "nolan").address == "nolan@vps:2222")
    }

    /// Contre le vrai OpenSSH de la machine : `MAESTRO_SSHD=port|utilisateur|clé|empreinte`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MAESTRO_SSHD"] != nil)) func vraiOpenSSH() async throws {
        let p = ProcessInfo.processInfo.environment["MAESTRO_SSHD"]!.split(separator: "|").map(String.init)
        let s = SSHServer(host: "127.0.0.1", port: Int(p[0])!, user: p[1], method: .key, fingerprint: p[3])
        let session = try await open(s, .key(SSHKey(stored: p[2])!))
        session.send(Array("echo resultat-$((40+2)); stty size; exit\n".utf8))
        var lu = ""
        for await b in session.output { lu += String(decoding: b, as: UTF8.self) }
        #expect(lu.contains("resultat-42"))
        #expect(lu.contains("24 80"))

        for (commande, code) in [("echo fait-$((40+2))", 0), ("echo avant\nexit 7", 7)] {
            let script = ProjectCommands(folder: "/tmp").script(commande)
            let session = try await SSHSession.open(s, credential: .key(SSHKey(stored: p[2])!), command: script, columns: 80, rows: 24)
            var lu = ""
            for await b in session.output { lu += String(decoding: b, as: UTF8.self) }
            #expect(lu.contains(code == 0 ? "fait-42" : "avant"))
            #expect(session.exitStatus == code)
        }
    }
}
