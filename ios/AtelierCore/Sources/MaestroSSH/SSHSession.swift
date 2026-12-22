import Foundation
import NIOConcurrencyHelpers
import NIOCore
import NIOPosix
import NIOSSH

/// Un terminal ouvert sur un serveur, pour un shell ou pour une seule commande.
public final class SSHSession: Sendable {
    /// Ce que le serveur écrit ; se termine avec la connexion.
    public let output: AsyncStream<[UInt8]>
    private let connection: Channel
    private let shell: Channel
    private let status: NIOLockedValueBox<Int?>

    /// Code de fin, connu une fois `output` terminé. nil : la connexion a été coupée avant.
    public var exitStatus: Int? { status.withLockedValue { $0 } }

    private init(output: AsyncStream<[UInt8]>, connection: Channel, shell: Channel, status: NIOLockedValueBox<Int?>) {
        self.output = output; self.connection = connection; self.shell = shell; self.status = status
    }

    private static let connectTimeout = TimeAmount.seconds(15)

    /// Le serveur est vérifié avant l'envoi de tout identifiant.
    public static func open(_ server: SSHServer, credential: SSHCredential, command: String? = nil, columns: Int, rows: Int) async throws -> SSHSession {
        let failure = NIOLockedValueBox<SSHError?>(nil)
        let status = NIOLockedValueBox<Int?>(nil)
        let (stream, continuation) = AsyncStream<[UInt8]>.makeStream()
        let bootstrap = ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .connectTimeout(connectTimeout)
            .channelOption(.socketOption(.so_keepalive), value: 1)
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    let configuration = SSHClientConfiguration(
                        userAuthDelegate: Authentication(user: server.user, credential: credential, failure: failure),
                        serverAuthDelegate: HostCheck(trusted: server.fingerprint, failure: failure)
                    )
                    try channel.pipeline.syncOperations.addHandler(
                        NIOSSHHandler(role: .client(configuration), allocator: channel.allocator, inboundChildChannelInitializer: nil)
                    )
                    try channel.pipeline.syncOperations.addHandler(CloseOnError())
                }
            }

        let connection: Channel
        do { connection = try await bootstrap.connect(host: server.host, port: server.port).get() } catch { throw SSHError.unreachable }

        do {
            let ready = connection.eventLoop.makePromise(of: Void.self)
            let shell = try await connection.eventLoop.flatSubmit {
                let promise = connection.eventLoop.makePromise(of: Channel.self)
                do {
                    try connection.pipeline.syncOperations.handler(type: NIOSSHHandler.self).createChannel(promise) { child, _ in
                        child.eventLoop.makeCompletedFuture {
                            // Sans quoi la fin de la sortie ferme le canal avant l'arrivée du code de fin.
                            if command != nil { try child.syncOptions?.setOption(.allowRemoteHalfClosure, value: true) }
                            try child.pipeline.syncOperations.addHandler(
                                Shell(command: command, columns: columns, rows: rows, ready: ready, output: continuation, status: status)
                            )
                        }
                    }
                } catch { promise.fail(error) }
                // Un refus ferme la connexion sans toujours répondre à l'ouverture du terminal.
                connection.closeFuture.whenComplete { _ in promise.fail(SSHError.closed); ready.fail(SSHError.closed) }
                return promise.futureResult
            }.get()
            try await ready.futureResult.get()
            return SSHSession(output: stream, connection: connection, shell: shell, status: status)
        } catch {
            continuation.finish()
            connection.close(promise: nil)
            throw failure.withLockedValue { $0 } ?? (error as? SSHError) ?? .closed
        }
    }

    public func send(_ bytes: [UInt8]) {
        shell.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(bytes: bytes))), promise: nil)
    }

    public func resize(columns: Int, rows: Int) {
        shell.triggerUserOutboundEvent(
            SSHChannelRequestEvent.WindowChangeRequest(terminalCharacterWidth: columns, terminalRowHeight: rows, terminalPixelWidth: 0, terminalPixelHeight: 0),
            promise: nil
        )
    }

    public func close() { connection.close(promise: nil) }
}

/// Propose l'identifiant une seule fois : le redemander veut dire que le serveur l'a refusé.
private final class Authentication: NIOSSHClientUserAuthenticationDelegate {
    private let user: String
    private let credential: SSHCredential
    private let failure: NIOLockedValueBox<SSHError?>
    private var tried = false

    init(user: String, credential: SSHCredential, failure: NIOLockedValueBox<SSHError?>) {
        self.user = user; self.credential = credential; self.failure = failure
    }

    func nextAuthenticationType(availableMethods: NIOSSHAvailableUserAuthenticationMethods, nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>) {
        let (method, offer): (NIOSSHAvailableUserAuthenticationMethods, NIOSSHUserAuthenticationOffer.Offer) = switch credential {
        case .password(let secret): (.password, .password(.init(password: secret)))
        case .key(let key): (.publicKey, .privateKey(.init(privateKey: NIOSSHPrivateKey(ed25519Key: key.key))))
        }
        guard !tried, availableMethods.contains(method) else {
            failure.withLockedValue { $0 = .refused }
            nextChallengePromise.fail(SSHError.refused)
            return
        }
        tried = true
        nextChallengePromise.succeed(NIOSSHUserAuthenticationOffer(username: user, serviceName: "", offer: offer))
    }
}

private final class HostCheck: NIOSSHClientServerAuthenticationDelegate {
    private let trusted: String?
    private let failure: NIOLockedValueBox<SSHError?>

    init(trusted: String?, failure: NIOLockedValueBox<SSHError?>) { self.trusted = trusted; self.failure = failure }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let fingerprint = hostKey.fingerprint
        if fingerprint == trusted { validationCompletePromise.succeed(()); return }
        let error = trusted == nil ? SSHError.unknownHost(fingerprint: fingerprint) : .changedHost(fingerprint: fingerprint)
        failure.withLockedValue { $0 = error }
        validationCompletePromise.fail(error)
    }
}

private final class CloseOnError: ChannelInboundHandler {
    typealias InboundIn = Any
    func errorCaught(context: ChannelHandlerContext, error: Error) { context.close(promise: nil) }
}

/// Demande un terminal puis un shell ou une commande, et relaie ce qu'ils écrivent.
private final class Shell: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    private let command: String?
    private let columns: Int, rows: Int
    private let status: NIOLockedValueBox<Int?>
    private let ready: EventLoopPromise<Void>
    private let output: AsyncStream<[UInt8]>.Continuation
    /// Le terminal, puis le shell.
    private var pendingReplies = 2

    init(command: String?, columns: Int, rows: Int, ready: EventLoopPromise<Void>, output: AsyncStream<[UInt8]>.Continuation, status: NIOLockedValueBox<Int?>) {
        self.command = command; self.status = status
        self.columns = columns; self.rows = rows; self.ready = ready; self.output = output
    }

    func channelActive(context: ChannelHandlerContext) {
        context.triggerUserOutboundEvent(SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: true, term: "xterm-256color", terminalCharacterWidth: columns, terminalRowHeight: rows,
            terminalPixelWidth: 0, terminalPixelHeight: 0, terminalModes: SSHTerminalModes([:])
        ), promise: nil)
        if let command {
            context.triggerUserOutboundEvent(SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true), promise: nil)
        } else {
            context.triggerUserOutboundEvent(SSHChannelRequestEvent.ShellRequest(wantReply: true), promise: nil)
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent:
            pendingReplies -= 1
            if pendingReplies == 0 { ready.succeed(()) }
        case let end as SSHChannelRequestEvent.ExitStatus:
            status.withLockedValue { $0 = end.exitStatus }
        case is ChannelFailureEvent:
            ready.fail(SSHError.closed)
            context.close(promise: nil)
        default: context.fireUserInboundEventTriggered(event)
        }
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        if case .byteBuffer(let buffer) = unwrapInboundIn(data).data { output.yield(Array(buffer.readableBytesView)) }
    }

    /// `exit` ferme le shell : la connexion n'a plus de raison d'être.
    func channelInactive(context: ChannelHandlerContext) {
        ready.fail(SSHError.closed)
        output.finish()
        context.channel.parent?.close(promise: nil)
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) { context.close(promise: nil) }
}
