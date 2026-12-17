//
//  ContentView.swift
//  FlowLauncher
//
//  Created by Yuta Tokoro on 2026/05/07.
//

import SwiftUI

struct ContentView: View {
    @Environment(\.appearsActive) private var appearsActive
    @State private var store = LauncherStore()
    @State private var isAddingApp = false
    @State private var droppedFiles: [URL] = []
    @State private var isOpeningDroppedFiles = false

    var body: some View {
        List {
            if store.items.isEmpty {
                ContentUnavailableView(
                    "アプリが未登録です",
                    systemImage: "app.dashed",
                    description: Text("下の追加ボタンから登録してください。")
                )
                .frame(maxWidth: .infinity, minHeight: 120)
            }

            ForEach(store.items) { item in
                LauncherItemRow(item: item)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("削除", systemImage: "trash", role: .destructive) {
                            store.remove(item)
                        }
                    }
            }

            Button {
                droppedFiles.removeAll()
                isAddingApp = true
            } label: {
                Label("アプリを追加", systemImage: "plus")
            }
            .frame(maxWidth: .infinity)
            .disabled(isOpeningDroppedFiles)
        }
        .frame(minWidth: 320, minHeight: 200)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !droppedFiles.isEmpty {
                DroppedFilesStatus(files: droppedFiles, isOpening: isOpeningDroppedFiles) {
                    droppedFiles.removeAll()
                }
            } else if !store.items.isEmpty {
                FileDropTarget(isEnabled: !isAddingApp && !isOpeningDroppedFiles) { files in
                    droppedFiles = files
                    AppDelegate.instance?.showLauncher()
                }
            }
        }
        .toolbar(.hidden, for: .windowToolbar)
        .background(
            KeyCaptureView(isEnabled: !isAddingApp, onKeyDown: handleKeyDown)
        )
        .sheet(isPresented: $isAddingApp) {
            AddLauncherItemView(store: store)
        }
        .alert(
            "エラー",
            isPresented: Binding(
                get: { store.lastErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        store.lastErrorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.lastErrorMessage ?? "")
        }
        .onExitCommand {
            if droppedFiles.isEmpty {
                AppDelegate.instance?.hideApp()
            } else if !isOpeningDroppedFiles {
                droppedFiles.removeAll()
            }
        }
        .onChange(of: appearsActive) { _, isActive in
            if !isActive {
                droppedFiles.removeAll()
            }
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        if isOpeningDroppedFiles { return true }
        guard !droppedFiles.isEmpty else {
            guard store.launch(matching: event) else { return false }
            AppDelegate.instance?.hideApp()
            return true
        }

        guard let item = store.item(matching: event) else { return false }
        guard !event.isARepeat else { return true }

        let files = droppedFiles
        isOpeningDroppedFiles = true
        Task {
            defer { isOpeningDroppedFiles = false }
            do {
                try await store.open(files, with: item)
                droppedFiles.removeAll()
                AppDelegate.instance?.hideApp()
            } catch {
                store.lastErrorMessage = "\(item.name) でファイルを開けませんでした。\n\(error.localizedDescription)"
            }
        }
        return true
    }
}

private struct DroppedFilesStatus: View {
    let files: [URL]
    let isOpening: Bool
    let onCancel: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                if files.count == 1, let file = files.first {
                    Text(file.lastPathComponent)
                        .lineLimit(1)
                } else {
                    Text("\(files.count) 件のファイル")
                }

                Text(isOpening ? "ファイルを開いています…" : "開くアプリのキーを押してください")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)

            Spacer()
            Button("キャンセル", action: onCancel)
                .disabled(isOpening)
        }
        .padding(12)
        .background(.bar)
    }
}

private struct LauncherItemRow: View {
    let item: LauncherItem

    var body: some View {
        HStack(spacing: 12) {
            AppIconView(item: item)

            Text(item.name)
                .lineLimit(1)

            Spacer()

            Text(item.displayKey)
                .font(.body.monospaced())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                .accessibilityLabel("キー \(item.displayKey)")
        }
        .padding(.vertical, 6)
    }
}

private struct AppIconView: View {
    let item: LauncherItem

    var body: some View {
        Image(nsImage: item.icon)
            .resizable()
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
    }
}
