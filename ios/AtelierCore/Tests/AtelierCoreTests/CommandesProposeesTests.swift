import Testing
@testable import AtelierCore

@Suite("Commandes proposées d'après le dépôt") struct CommandesProposeesTests {
    private let doc = """
    ## 10. Démarrer le service
    ```bash
    systemctl enable --now candidatures
    ```
    ## 12. Mise à jour

    Sur le VPS :
    ```bash
    cd /opt/candidatures
    git pull --ff-only
    systemctl restart candidatures
    ```
    ## 13. Vérification
    ```bash
    echo non
    ```
    """

    @Test func reprendLaMiseAJourDeLaDoc() {
        let c = SuggestedCommand.find(paths: ["deploy/candidatures.service"], docs: [doc])
        #expect(c.map(\.name) == ["Mettre à jour", "État du service", "Journaux"])
        #expect(c[0].command == "cd /opt/candidatures\ngit pull --ff-only\nsystemctl restart candidatures")
        #expect(c[1].command == "systemctl status candidatures --no-pager")
        #expect(c[2].command == "journalctl -u candidatures -n 100 --no-pager")
    }

    /// Un exemple à trous n'est pas une commande.
    @Test func ignoreLesExemplesATrous() {
        #expect(SuggestedCommand.find(paths: [], docs: ["# Update\n```sh\nssh <serveur>\n```"]).isEmpty)
    }

    @Test func dockerSansDoc() {
        let c = SuggestedCommand.find(paths: ["docker-compose.yml"], docs: ["# Mon app"])
        #expect(c.first?.command == "git pull --ff-only\ndocker compose up -d --build")
        #expect(c.contains { $0.command.hasPrefix("docker compose logs") })
    }

    @Test func nomDeServiceDouteuxIgnore() {
        #expect(SuggestedCommand.find(paths: ["x; rm -rf.service", "app@.service"], docs: []).isEmpty)
    }

    @Test func rienDeConnu() {
        #expect(SuggestedCommand.find(paths: ["index.html"], docs: ["# Site\n```bash\nnpm i\n```"]).isEmpty)
    }
}
