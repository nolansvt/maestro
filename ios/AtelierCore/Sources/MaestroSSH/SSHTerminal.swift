#if os(iOS)
import SwiftTerm
import SwiftUI

/// Terminal complet (couleurs, `nano`, `top`…) relié à une session.
public struct SSHTerminal: UIViewRepresentable {
    private let session: SSHSession
    /// Ouvre le clavier d'emblée ; sinon il vient en touchant le terminal, par exemple pour un mot de passe sudo.
    private let keyboard: Bool
    /// Appelé quand le serveur a fermé la connexion.
    private let onEnd: @MainActor () -> Void

    public init(session: SSHSession, keyboard: Bool = true, onEnd: @escaping @MainActor () -> Void) {
        self.session = session
        self.keyboard = keyboard
        self.onEnd = onEnd
    }

    public func makeUIView(context: Context) -> TerminalView {
        let view = TerminalView(frame: .zero, font: .monospacedSystemFont(ofSize: 13, weight: .regular))
        view.terminalDelegate = context.coordinator
        view.nativeBackgroundColor = UIColor(red: 0.043, green: 0.059, blue: 0.09, alpha: 1)
        view.nativeForegroundColor = UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1)
        view.accessibilityLabel = "Terminal"
        context.coordinator.lecture = Task { [weak view, session, onEnd] in
            for await bytes in session.output { view?.feed(byteArray: bytes[...]) }
            if !Task.isCancelled { onEnd() }
        }
        if keyboard { Task { [weak view] in _ = view?.becomeFirstResponder() } }
        return view
    }

    public func updateUIView(_ view: TerminalView, context: Context) {}

    public static func dismantleUIView(_ view: TerminalView, coordinator: Coordinator) { coordinator.lecture?.cancel() }

    public func makeCoordinator() -> Coordinator { Coordinator(session: session) }

    @MainActor public final class Coordinator: NSObject, TerminalViewDelegate {
        private let session: SSHSession
        var lecture: Task<Void, Never>?

        init(session: SSHSession) { self.session = session }

        public func send(source: TerminalView, data: ArraySlice<UInt8>) { session.send(Array(data)) }

        public func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            guard newCols > 0, newRows > 0 else { return }
            session.resize(columns: newCols, rows: newRows)
        }

        // Le serveur ne décide ni du presse-papiers, ni des liens ouverts sur l'iPhone.
        public func clipboardCopy(source: TerminalView, content: Data) {}
        public func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
        public func setTerminalTitle(source: TerminalView, title: String) {}
        public func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        public func scrolled(source: TerminalView, position: Double) {}
        public func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
#endif
