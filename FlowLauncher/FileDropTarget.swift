import AppKit
import SwiftUI

struct FileDropTarget: View {
    let isEnabled: Bool
    let onDrop: ([URL]) -> Void
    @State private var isTargeted = false

    var body: some View {
        FileDropReceiver(isEnabled: isEnabled, isTargeted: $isTargeted, onDrop: onDrop)
            .overlay {
                Label("ファイルをここにドロップ", systemImage: "arrow.down.doc")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(.bar)
            .overlay {
                if isTargeted {
                    Rectangle()
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
    }
}

private struct FileDropReceiver: NSViewRepresentable {
    let isEnabled: Bool
    @Binding var isTargeted: Bool
    let onDrop: ([URL]) -> Void

    func makeNSView(context: Context) -> ReceiverView {
        let view = ReceiverView()
        view.registerForDraggedTypes([.fileURL])
        return view
    }

    func updateNSView(_ view: ReceiverView, context: Context) {
        view.isEnabled = isEnabled
        view.onTargetChanged = { isTargeted = $0 }
        view.onDrop = onDrop
    }
}

private final class ReceiverView: NSView {
    var isEnabled = false
    var onTargetChanged: ((Bool) -> Void)?
    var onDrop: (([URL]) -> Void)?

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let canAccept = isEnabled && sender.draggingSourceOperationMask.contains(.copy)
        onTargetChanged?(canAccept)
        return canAccept ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onTargetChanged?(false)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isEnabled && sender.draggingSourceOperationMask.contains(.copy)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onTargetChanged?(false)
        guard isEnabled,
            let urls = sender.draggingPasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]
            ) as? [URL],
            !urls.isEmpty
        else {
            return false
        }

        onDrop?(urls)
        return true
    }
}
