import SwiftUI
import StoreKit
import UIKit
import UniformTypeIdentifiers

private let mobileAccent = Color(red: 0.79, green: 0.81, blue: 1.0)
private let mobileInteractiveTint = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.79, green: 0.81, blue: 1.0, alpha: 1)
        : UIColor(red: 0.36, green: 0.38, blue: 0.72, alpha: 1)
})

struct MobileEditorView: View {
    let runtime: MobileRuntime
    @EnvironmentObject private var scriptManager: ScriptManager

    @State private var path: [UUID] = []
    @State private var searchText = ""
    @State private var isImportingScript = false
    @State private var importError: String?
    @State private var scriptToDelete: UUID?

    private var filteredScripts: [Script] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return scriptManager.scripts }
        return scriptManager.scripts.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.content.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if case .failed = scriptManager.saveState {
                    Section {
                        MobileSaveStatus()
                    }
                }

                Section {
                    ForEach(filteredScripts) { script in
                        NavigationLink(value: script.id) {
                            MobileScriptRow(script: script)
                        }
                        .contextMenu {
                            ShareLink(
                                item: ScriptTextTransfer(name: script.name, content: script.content),
                                preview: SharePreview(
                                    script.name,
                                    image: Image(systemName: "doc.text")
                                )
                            ) {
                                Label(kyuvaText("Share Text File"), systemImage: "square.and.arrow.up")
                            }
                            .disabled(runtime.isQA)

                            Button(role: .destructive) {
                                scriptToDelete = script.id
                            } label: {
                                Label(kyuvaText("Delete Script"), systemImage: "trash")
                            }
                            .disabled(scriptManager.scripts.count <= 1)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                scriptToDelete = script.id
                            } label: {
                                Label(kyuvaText("Delete"), systemImage: "trash")
                            }
                            .disabled(scriptManager.scripts.count <= 1)
                        }
                    }
                } header: {
                    Text(kyuvaText("Stored only on this device"))
                }
            }
            .listStyle(.plain)
            .overlay {
                if case .failed = scriptManager.saveState {
                    EmptyView()
                } else if filteredScripts.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            .navigationTitle(kyuvaText("Scripts"))
            .searchable(text: $searchText, prompt: kyuvaText("Search scripts"))
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        isImportingScript = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .accessibilityLabel(kyuvaText("Import text file"))
                    .disabled(runtime.isQA || scriptManager.loadError != nil)

                    Button {
                        createScript()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(kyuvaText("New script"))
                    .disabled(scriptManager.loadError != nil)
                }
            }
            .navigationDestination(for: UUID.self) { scriptId in
                MobileScriptEditorView(scriptId: scriptId, runtime: runtime)
            }
        }
        .tint(mobileInteractiveTint)
        .fileImporter(
            isPresented: $isImportingScript,
            allowedContentTypes: [.plainText, .text],
            allowsMultipleSelection: false
        ) { result in
            guard !runtime.isQA, scriptManager.loadError == nil else { return }
            do {
                guard let url = try result.get().first else {
                    throw ScriptTextImportError.noFile
                }
                let script = try scriptManager.importScript(from: url)
                path = [script.id]
            } catch {
                importError = error.localizedDescription
            }
        }
        .alert(kyuvaText("Delete this script?"), isPresented: deleteConfirmationBinding) {
            Button(kyuvaText("Cancel"), role: .cancel) {
                scriptToDelete = nil
            }
            Button(kyuvaText("Delete"), role: .destructive) {
                deletePendingScript()
            }
        } message: {
            Text(kyuvaText("This cannot be undone."))
        }
        .alert(kyuvaText("Couldn’t Import Script"), isPresented: importErrorBinding) {
            Button(kyuvaText("OK"), role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? kyuvaText("Choose a UTF-8 plain-text file up to 1 MB."))
        }
    }

    private func createScript() {
        guard scriptManager.loadError == nil else { return }
        scriptManager.createNewScript()
        if let id = scriptManager.selectedScriptId {
            path = [id]
        }
    }

    private func deletePendingScript() {
        guard let id = scriptToDelete,
              let index = scriptManager.scripts.firstIndex(where: { $0.id == id }) else {
            scriptToDelete = nil
            return
        }
        scriptManager.deleteScripts(at: IndexSet(integer: index))
        scriptToDelete = nil
    }

    private var deleteConfirmationBinding: Binding<Bool> {
        Binding(
            get: { scriptToDelete != nil },
            set: { isPresented in
                if !isPresented { scriptToDelete = nil }
            }
        )
    }

    private var importErrorBinding: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { isPresented in
                if !isPresented { importError = nil }
            }
        )
    }
}

private struct MobileSaveStatus: View {
    @EnvironmentObject private var scriptManager: ScriptManager

    var body: some View {
        switch scriptManager.saveState {
        case .pending:
            Label(kyuvaText("Unsaved changes"), systemImage: "pencil.circle")
        case .saving:
            Label(kyuvaText("Saving…"), systemImage: "arrow.triangle.2.circlepath")
        case .saved:
            Label(kyuvaText("Saved locally"), systemImage: "checkmark.circle")
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Label(scriptManager.loadError == nil ? kyuvaText("Not saved") : kyuvaText("Couldn't open your scripts"),
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                Text(message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(scriptManager.loadError == nil ? kyuvaText("Retry Save") : kyuvaText("Retry Opening")) {
                    scriptManager.retrySave()
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

private struct MobileScriptRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let script: Script

    private var preview: String {
        script.lines.first ?? kyuvaText("Empty script")
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                scriptSummary
            } else {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "doc.text")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)

                    scriptSummary
                }
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var scriptSummary: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(script.name)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)

            Text(preview)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Text(kyuvaText("Words: %d", script.wordCount(excludingStageDirections: false)))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

private struct MobileScriptEditorView: View {
    let scriptId: UUID
    let runtime: MobileRuntime

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.requestReview) private var requestReview
    @EnvironmentObject private var scriptManager: ScriptManager

    @State private var isPresenting = false
    @State private var isShowingSettings = false
    @State private var isConfirmingDelete = false

    private var selectedIndex: Int? {
        scriptManager.scripts.firstIndex { $0.id == scriptId }
    }

    var body: some View {
        Group {
            if let script = currentScript {
                VStack(alignment: .leading, spacing: 0) {
                    TextField(kyuvaText("Script title"), text: nameBinding)
                        .font(.title2.bold())
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .accessibilityLabel(kyuvaText("Script title"))

                    VStack(alignment: .leading, spacing: 6) {
                        scriptMetadata(for: script)
                        MobileSaveStatus()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)

                    Divider()

                    TextEditor(text: contentBinding)
                        .font(.body)
                        .lineSpacing(5)
                        .scrollContentBackground(.hidden)
                        .overlay(alignment: .topLeading) {
                            if script.content.isEmpty {
                                Text(kyuvaText("Script text"))
                                    .font(.body)
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 5)
                                    .padding(.top, 8)
                                    .accessibilityHidden(true)
                                    .allowsHitTesting(false)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(Color(uiColor: .systemBackground))
                        .accessibilityLabel(kyuvaText("Script text"))
                }
                .frame(maxWidth: 840)
                .frame(maxWidth: .infinity)
                .safeAreaInset(edge: .bottom) {
                    ViewThatFits(in: .horizontal) {
                        if !dynamicTypeSize.isAccessibilitySize {
                            HStack(spacing: 12) {
                                promptSettingsButton
                                presentButton(isDisabled: script.lines.isEmpty)
                            }
                        }

                        VStack(spacing: 10) {
                            promptSettingsButton
                            presentButton(isDisabled: script.lines.isEmpty)
                        }
                    }
                    .frame(maxWidth: 720)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .overlay(alignment: .top) {
                        Divider().allowsHitTesting(false)
                    }
                }
            } else {
                ContentUnavailableView(
                    kyuvaText("Script Not Found"),
                    systemImage: "doc.text.magnifyingglass",
                    description: Text(kyuvaText("Return to the library and choose another script."))
                )
            }
        }
        .navigationTitle(kyuvaText("Edit Script"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let script = currentScript {
                        ShareLink(
                            item: ScriptTextTransfer(name: script.name, content: script.content),
                            preview: SharePreview(
                                script.name,
                                image: Image(systemName: "doc.text")
                            )
                        ) {
                            Label(kyuvaText("Share Text File"), systemImage: "square.and.arrow.up")
                        }
                        .disabled(runtime.isQA)
                    }

                    Divider()

                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label(kyuvaText("Delete Script"), systemImage: "trash")
                    }
                    .disabled(scriptManager.scripts.count <= 1)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel(kyuvaText("Script actions"))
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            NavigationStack {
                MobilePromptSettingsView(runtime: runtime)
            }
            .presentationDetents(
                dynamicTypeSize.isAccessibilitySize || UIDevice.current.userInterfaceIdiom == .pad
                    ? [.large] : [.medium, .large]
            )
        }
        .fullScreenCover(isPresented: $isPresenting) {
            if let script = currentScript {
                MobilePromptView(script: script, runtime: runtime)
            }
        }
        .onAppear {
            scriptManager.selectedScriptId = scriptId
        }
        .onChange(of: isPresenting) { _, isPresented in
            guard !runtime.isQA, !isPresented, ReviewPromptPolicy().claimPendingRequest() else { return }

            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                requestReview()
            }
        }
        .alert(kyuvaText("Delete this script?"), isPresented: $isConfirmingDelete) {
            Button(kyuvaText("Cancel"), role: .cancel) { }
            Button(kyuvaText("Delete"), role: .destructive) {
                deleteScript()
            }
        } message: {
            Text(kyuvaText("This cannot be undone."))
        }
    }

    private var currentScript: Script? {
        scriptManager.scripts.first { $0.id == scriptId }
    }

    @ViewBuilder
    private func scriptMetadata(for script: Script) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                Label(
                    kyuvaText("Words: %d", script.wordCount(excludingStageDirections: false)),
                    systemImage: "text.word.spacing"
                )
                if !script.lines.isEmpty {
                    Label(estimatedDuration(for: script), systemImage: "clock")
                }
            }
        } else {
            HStack(spacing: 12) {
                Label(
                    kyuvaText("Words: %d", script.wordCount(excludingStageDirections: false)),
                    systemImage: "text.word.spacing"
                )
                if !script.lines.isEmpty {
                    Label(estimatedDuration(for: script), systemImage: "clock")
                }
            }
        }
    }

    private var promptSettingsButton: some View {
        Button {
            isShowingSettings = true
        } label: {
            Label(kyuvaText("Prompt"), systemImage: "textformat.size")
                .foregroundStyle(Color(uiColor: .label))
                .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 12))
        .tint(Color(uiColor: .label))
    }

    private func presentButton(isDisabled: Bool) -> some View {
        Button {
            presentScript()
        } label: {
            Label(kyuvaText("Present"), systemImage: "play.fill")
                .font(.headline)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 12))
        .tint(mobileAccent)
        .disabled(isDisabled || scriptManager.loadError != nil)
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { currentScript?.name ?? "" },
            set: { scriptManager.updateScriptName(scriptId, name: $0) }
        )
    }

    private var contentBinding: Binding<String> {
        Binding(
            get: { currentScript?.content ?? "" },
            set: { scriptManager.updateScriptContent(scriptId, content: $0) }
        )
    }

    private func estimatedDuration(for script: Script) -> String {
        let seconds = max(1, Int((Double(script.wordCount(excludingStageDirections: true)) / 150 * 60).rounded()))
        return seconds >= 60
            ? kyuvaText("About %@", String(format: "%d:%02d", seconds / 60, seconds % 60))
            : kyuvaText("About %d s", seconds)
    }

    private func presentScript() {
        guard scriptManager.loadError == nil else { return }
        scriptManager.selectedScriptId = scriptId
        guard case .success = scriptManager.flushPendingSave() else { return }
        isPresenting = true
    }

    private func deleteScript() {
        guard let index = selectedIndex else { return }
        scriptManager.deleteScripts(at: IndexSet(integer: index))
        dismiss()
    }
}
