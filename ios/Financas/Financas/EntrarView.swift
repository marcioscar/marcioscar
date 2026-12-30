import SwiftUI

struct EntrarView: View {
    @Environment(Loja.self) private var loja
    @Environment(Cadeado.self) private var cadeado
    @State private var email = ""
    @State private var senha = ""
    @State private var erro: String?
    @State private var entrando = false

    var body: some View {
        Form {
            Section {
                TextField("E-mail", text: $email)
                    .textContentType(.username).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Senha", text: $senha).textContentType(.password).onSubmit(entrar)
            } header: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Finanças").font(.largeTitle.bold()).foregroundStyle(Color.primary)
                    Text("Entre com a mesma conta do site.").font(.subheadline)
                }
                .textCase(nil).padding(.vertical, 16)
            } footer: {
                if let erro { Text(erro).foregroundStyle(.red) }
            }
            Button(action: entrar) {
                HStack { Spacer(); if entrando { ProgressView() } else { Text("Entrar").fontWeight(.semibold) }; Spacer() }
            }
            .disabled(entrando || email.isEmpty || senha.isEmpty)
        }
    }

    private func entrar() {
        guard !entrando, !email.isEmpty, !senha.isEmpty else { return }
        entrando = true
        Task {
            defer { entrando = false }
            do {
                try await loja.entrar(email: email.trimmingCharacters(in: .whitespaces), senha: senha)
                senha = ""
                cadeado.abrirDepoisDaSenha()
            } catch { erro = error.localizedDescription }
        }
    }
}
