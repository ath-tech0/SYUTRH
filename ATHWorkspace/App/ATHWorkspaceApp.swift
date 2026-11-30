import Foundation
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

@main
struct ATHWorkspaceApp: App {
    @StateObject private var license = LicenseVault().model()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabView {
                WorkspaceScreen()
                    .tabItem { Label("Files", systemImage: "folder") }
                LicenseScreen(model: license)
                    .tabItem { Label("License", systemImage: "key.horizontal") }
            }
            .tint(AppTheme.accent)
            .task { license.restore() }
            .onChange(of: scenePhase) { phase in
                if phase == .active { license.refreshExpiry() }
            }
        }
    }
}

@MainActor
private final class WorkspaceScreenState: ObservableObject {
    @Published var files = [URL]()
    @Published var search = ""
    @Published var showImporter = false
    @Published var importing = false
    @Published var preview: URL?
    @Published var pendingDelete: URL?
    @Published var message: String?
}

private struct WorkspaceScreen: View {
    @StateObject private var state = WorkspaceScreenState()
    private static let types = WorkspaceStore.allowedExtensions.sorted().compactMap { UTType(filenameExtension: $0) }

    private func store() throws -> WorkspaceStore {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        return WorkspaceStore(root: support.appendingPathComponent("Workspace", isDirectory: true))
    }

    private var visibleFiles: [URL] {
        let query = state.search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? state.files : state.files.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { state.showImporter = true } label: { Label("Import a file", systemImage: "square.and.arrow.down") }
                        .disabled(state.importing)
                    if state.importing { ProgressView("Copying to your workspace…") }
                } header: {
                    HStack(spacing: 12) {
                        AppLogo(size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("ATH Workspace").font(.headline)
                            Text("Private files on this device").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .textCase(nil)
                    .padding(.vertical, 8)
                } footer: {
                    Text("Choose a text file, PDF or image up to 25 MiB. ATH Workspace works with a local copy and never changes the original.")
                }
                Section("Your files") {
                    if visibleFiles.isEmpty {
                        Label(state.search.isEmpty ? "No files yet" : "No matching files", systemImage: "doc")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visibleFiles, id: \.self) { file in
                        Button { state.preview = file } label: {
                            HStack {
                                AppRowIcon(systemName: "doc")
                                Text(file.lastPathComponent).foregroundStyle(.primary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) { state.pendingDelete = file } label: { Label("Delete", systemImage: "trash") }
                        }
                        .contextMenu {
                            Button(role: .destructive) { state.pendingDelete = file } label: { Label("Delete local copy", systemImage: "trash") }
                        }
                    }
                }
            }
            .navigationTitle("Files")
            .searchable(text: $state.search, prompt: "Search workspace")
            .task { reload() }
            .quickLookPreview($state.preview)
            .fileImporter(isPresented: $state.showImporter, allowedContentTypes: Self.types) { result in
                switch result {
                case .success(let file): importSelected(file)
                case .failure: state.message = "The selected file couldn't be opened."
                }
            }
            .confirmationDialog("Delete this local copy?", isPresented: Binding(get: { state.pendingDelete != nil }, set: { if !$0 { state.pendingDelete = nil } }), titleVisibility: .visible) {
                Button("Delete local copy", role: .destructive) {
                    if let file = state.pendingDelete {
                        do { try store().remove(named: file.lastPathComponent); reload() }
                        catch { state.message = error.localizedDescription }
                    }
                    state.pendingDelete = nil
                }
            } message: { Text(state.pendingDelete?.lastPathComponent ?? "") }
            .alert("Couldn't complete this action", isPresented: Binding(get: { state.message != nil }, set: { if !$0 { state.message = nil } })) {
                Button("OK", role: .cancel) { state.message = nil }
            } message: { Text(state.message ?? "") }
        }
    }

    private func reload() {
        do { state.files = try store().list() }
        catch { state.message = error.localizedDescription }
    }

    private func importSelected(_ file: URL) {
        state.importing = true
        Task {
            defer { state.importing = false }
            do {
                let workspace = try store()
                try await Task.detached(priority: .userInitiated) {
                    let scoped = file.startAccessingSecurityScopedResource()
                    defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                    var coordinationError: NSError?
                    var importResult: Result<Void, Error>?
                    NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordinationError) { selected in
                        importResult = Result { try workspace.importFile(selected) }
                    }
                    if let coordinationError { throw coordinationError }
                    guard let importResult else { throw WorkspaceStore.StoreError.invalidFile }
                    try importResult.get()
                }.value
                reload()
            } catch { state.message = (error as? WorkspaceStore.StoreError)?.localizedDescription ?? "The selected file couldn't be copied." }
        }
    }
}

@MainActor
private final class LicenseFormState: ObservableObject {
    @Published var key = ""
    @Published var remember = false
}

private struct LicenseScreen: View {
    @ObservedObject var model: LicenseModel
    @StateObject private var form = LicenseFormState()

    var body: some View {
        NavigationStack {
            Form {
                Section("Verification status") {
                    switch model.phase {
                    case .notVerified: Label("Not verified", systemImage: "key.horizontal")
                    case .checking: ProgressView("Verifying…")
                    case .active(let until):
                        Label("License active", systemImage: "checkmark.circle")
                        if let until { Text("Expires \(until.formatted(date: .abbreviated, time: .omitted))") }
                    case .expired: Label("License expired", systemImage: "clock")
                    case .invalid: Label("License not active", systemImage: "exclamationmark.circle")
                    case .unavailable(let message): Text(message)
                    }
                    if let storageMessage = model.storageMessage { Text(storageMessage).foregroundStyle(.secondary) }
                }
                Section {
                    SecureField("Access key", text: $form.key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("licenseAccessKey")
                    Toggle("Remember key on this device", isOn: $form.remember)
                    Button("Verify access key") {
                        model.verify(form.key, remember: form.remember)
                        form.key = ""
                    }
                    .disabled(model.phase == .checking || form.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if model.hasSavedKey || model.storageMessage != nil {
                        Button("Retry saved key") { model.retrySavedKey() }.disabled(model.phase == .checking)
                    }
                    if model.hasSavedKey { Button("Forget saved key", role: .destructive) { model.forgetKey() } }
                } header: { Text("Access key") } footer: {
                    Text("Verification sends your access key and a random installation ID to the ATH license service. Turning Remember off and tapping Verify clears any previously saved key. Your workspace files aren't sent. Basic local file tools work without an access key.")
                }
            }
            .navigationTitle("License")
        }
    }
}
