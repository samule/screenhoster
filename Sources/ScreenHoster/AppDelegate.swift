import AppKit
import Carbon
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum State { case idle, capturing, uploading, error }

    private let auth = GoogleAuth()
    private lazy var drive = DriveClient(auth: auth)
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var state: State = .idle { didSet { updateIcon() } }
    private var accountEmail: String?
    /// Captura que no se pudo subir; se puede reintentar desde el menú.
    private var failedFile: URL?

    // MARK: - Ciclo de vida

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        updateIcon()

        Notifier.shared.setUp()

        // ⌘⇧8: capturar y subir.
        hotKey = HotKey(keyCode: kVK_ANSI_8, modifiers: cmdKey | shiftKey, id: 1) { [weak self] in
            Task { @MainActor in self?.captureAndUpload() }
        }

        if OAuthClient.load() == nil {
            promptForCredentials()
        } else if auth.isSignedIn {
            Task { await refreshAccountEmail() }
        }
    }

    // MARK: - Menú

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let account: String
        if OAuthClient.load() == nil {
            account = "Falta configurar las credenciales de Google"
        } else if auth.isSignedIn {
            account = "Conectado: \(accountEmail ?? "Google Drive")"
        } else {
            account = "No conectado a Google Drive"
        }
        let header = NSMenuItem(title: account, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let capture = item("Capturar y subir", #selector(captureFromMenu), key: "8")
        capture.keyEquivalentModifierMask = [.command, .shift]
        capture.isEnabled = state != .capturing && state != .uploading
        menu.addItem(capture)

        if failedFile != nil {
            menu.addItem(item("Reintentar la subida que falló", #selector(retryFailedUpload)))
        }

        let recents = RecentUploads.all
        let copyLast = item("Copiar el último link", #selector(copyLastLink))
        copyLast.isEnabled = !recents.isEmpty
        menu.addItem(copyLast)

        let recentItem = NSMenuItem(title: "Recientes", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        for record in recents {
            let entry = item(formatter.string(from: record.date), #selector(copyRecentLink(_:)))
            entry.representedObject = record.link
            entry.toolTip = record.link
            submenu.addItem(entry)
        }
        if recents.isEmpty {
            let empty = NSMenuItem(title: "Todavía no subiste capturas", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        } else {
            submenu.addItem(.separator())
            let hint = NSMenuItem(title: "Clic para copiar el link", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            submenu.addItem(hint)
        }
        recentItem.submenu = submenu
        menu.addItem(recentItem)

        menu.addItem(.separator())
        let openFolder = item("Abrir la carpeta en Google Drive", #selector(openDriveFolder))
        openFolder.isEnabled = DriveClient.cachedFolderID != nil
        menu.addItem(openFolder)

        if auth.isSignedIn {
            menu.addItem(item("Cerrar sesión de Google", #selector(signOut)))
        } else {
            menu.addItem(item("Iniciar sesión con Google…", #selector(signInFromMenu)))
        }
        menu.addItem(item("Configurar credenciales de Google…", #selector(promptForCredentials)))
        let login = item("Abrir al iniciar sesión en la Mac", #selector(toggleLoginItem))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("Salir de Screen Hoster", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func updateIcon() {
        let symbol: String
        switch state {
        case .idle: symbol = "camera.viewfinder"
        case .capturing: symbol = "viewfinder"
        case .uploading: symbol = "icloud.and.arrow.up"
        case .error: symbol = "exclamationmark.triangle"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Screen Hoster")
        image?.isTemplate = true
        statusItem?.button?.image = image
    }

    // MARK: - Captura y subida

    @objc private func captureFromMenu() { captureAndUpload() }

    func captureAndUpload() {
        guard state != .capturing && state != .uploading else { return }
        guard OAuthClient.load() != nil else { promptForCredentials(); return }

        Task {
            if !auth.isSignedIn {
                guard await signIn() else { return }
            }
            guard Screenshot.ensurePermission() else {
                showAlert(
                    "Falta el permiso de Grabación de pantalla",
                    "Activá Screen Hoster en Configuración del Sistema → Privacidad y seguridad → Grabación de pantalla, y después volvé a abrir la app."
                )
                return
            }
            state = .capturing
            do {
                guard let file = try await Screenshot.captureInteractive() else {
                    state = .idle // el usuario canceló con Esc
                    return
                }
                await upload(file)
            } catch {
                fail(error)
            }
        }
    }

    @objc private func retryFailedUpload() {
        guard let file = failedFile, state != .uploading else { return }
        Task { await upload(file) }
    }

    private func upload(_ file: URL) async {
        state = .uploading
        do {
            let folderID = try await drive.ensureFolder()
            let fileID = try await drive.uploadPNG(file, name: file.lastPathComponent, folderID: folderID)
            try await drive.makePublic(fileID: fileID)
            let link = DriveClient.publicImageLink(fileID: fileID)

            copyToClipboard(link)
            RecentUploads.add(UploadRecord(name: file.lastPathComponent, link: link, fileID: fileID, date: Date()))
            try? FileManager.default.removeItem(at: file)
            failedFile = nil
            state = .idle
            Notifier.shared.post(title: "Link copiado", body: "Ya podés pegarlo en WhatsApp. Tocá para abrirlo.", link: link)
        } catch {
            failedFile = file
            fail(error)
        }
    }

    private func fail(_ error: Error) {
        state = .error
        let retry = failedFile != nil ? " La captura quedó guardada: podés reintentar desde el menú." : ""
        Notifier.shared.post(title: "No se pudo subir la captura", body: error.localizedDescription + retry)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if self?.state == .error { self?.state = .idle }
        }
    }

    // MARK: - Links

    @objc private func copyLastLink() {
        if let link = RecentUploads.all.first?.link { copyToClipboard(link) }
    }

    @objc private func copyRecentLink(_ sender: NSMenuItem) {
        if let link = sender.representedObject as? String { copyToClipboard(link) }
    }

    @objc private func openDriveFolder() {
        if let id = DriveClient.cachedFolderID { NSWorkspace.shared.open(DriveClient.folderLink(folderID: id)) }
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: - Cuenta de Google

    @objc private func signInFromMenu() {
        Task { await signIn() }
    }

    @discardableResult
    private func signIn() async -> Bool {
        guard OAuthClient.load() != nil else { promptForCredentials(); return false }
        Notifier.shared.post(title: "Autorizá Screen Hoster", body: "Se abrió el navegador para conectar tu Google Drive.", sound: false)
        do {
            try await auth.signIn()
            _ = try await drive.ensureFolder()
            await refreshAccountEmail()
            Notifier.shared.post(title: "Google Drive conectado", body: "Apretá ⌘⇧8 para capturar y compartir.")
            return true
        } catch {
            showAlert("No se pudo iniciar sesión", error.localizedDescription)
            return false
        }
    }

    private func refreshAccountEmail() async {
        accountEmail = try? await drive.accountEmail()
    }

    @objc private func signOut() {
        Task {
            await auth.signOut()
            accountEmail = nil
        }
    }

    @objc func promptForCredentials() {
        let alert = NSAlert()
        alert.messageText = "Credenciales de Google"
        alert.informativeText = "Pegá el Client ID y el Client secret del cliente OAuth (tipo \"App de escritorio\") que creaste en Google Cloud. El README explica cómo crearlo."

        let idField = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        idField.placeholderString = "Client ID (…apps.googleusercontent.com)"
        let secretField = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        secretField.placeholderString = "Client secret (GOCSPX-…)"
        if let current = OAuthClient.load() {
            idField.stringValue = current.id
            secretField.stringValue = current.secret
        }
        let stack = NSStackView(views: [idField, secretField])
        stack.orientation = .vertical
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 360, height: 56)
        alert.accessoryView = stack
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")
        alert.window.initialFirstResponder = idField

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let id = idField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secretField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !secret.isEmpty else { return }

        let changed = OAuthClient.load()?.id != id
        OAuthClient(id: id, secret: secret).save()
        if changed || !auth.isSignedIn {
            Task {
                if changed { await auth.signOut() }
                await signIn()
            }
        }
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showAlert("No se pudo cambiar el inicio automático", error.localizedDescription)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
