import SwiftUI

/// Quem faz o Mac Orbe. Só entra quem contribuiu com código.
/// Para acrescentar alguém, adicione uma linha em `Contributor.all`.
struct Contributor: Identifiable {
    let name: String
    /// O que a pessoa fez no código, em uma frase.
    let work: String
    var linkedIn: String? = nil
    var gitHub: String? = nil
    var id: String { name }

    static let owner = Contributor(
        name: "Felipe Couto",
        work: "Criador e dono do Mac Orbe.",
        linkedIn: "https://www.linkedin.com/in/fhecout/",
        gitHub: "https://github.com/fhecout")

    static let all: [Contributor] = [
        Contributor(
            name: "Nicolas Almeida",
            work: "Fez os visuais e os modos do Orbe, a porcentagem de uso no notch, o aviso de versão nova e a automação que publica cada versão.",
            linkedIn: "https://www.linkedin.com/in/nicolas-almeida-/",
            gitHub: "https://github.com/AlmeidaSNicolas"),
        Contributor(
            name: "Lucas Canto",
            work: "Fez a capa do álbum aparecer sozinha no player e o uso do Claude Code, Codex, Antigravity e Grok no notch.",
            linkedIn: "https://www.linkedin.com/in/lucaslimacanto/",
            gitHub: "https://github.com/eulucaslim"),
    ]
}

/// Seções "Criado por" e "Contribuições" da página Sobre.
struct ContributorsSection: View {
    var body: some View {
        Section("Criado por") {
            ContributorRow(person: .owner, tint: NotchColors.orange)
        }
        Section {
            ForEach(Contributor.all) { ContributorRow(person: $0, tint: NotchColors.blue) }
        } header: {
            Text("Contribuições")
        } footer: {
            Text("O código é aberto. Quem contribui com código entra nesta lista.")
        }
    }
}

private struct ContributorRow: View {
    let person: Contributor
    let tint: Color

    private var initials: String {
        person.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(initials)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(tint))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name).font(.system(size: 13, weight: .semibold))
                Text(person.work).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let url = person.linkedIn.flatMap(URL.init(string:)) {
                Link("LinkedIn", destination: url).accessibilityLabel("LinkedIn de \(person.name)")
            }
            if let url = person.gitHub.flatMap(URL.init(string:)) {
                Link("GitHub", destination: url).accessibilityLabel("GitHub de \(person.name)")
            }
        }
        .padding(.vertical, 2)
    }
}
