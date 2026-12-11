import SwiftUI
import PhotosUI
import ImageIO

extension WorkspaceStore {
    var photoBlocked: Bool {
        guard photoData != nil else { return false }
        for word in draft.split(whereSeparator: \.isWhitespace) where word.first == "@" {
            let id = String(word.dropFirst())
            if let choice = catalog.first(where: { $0.id == id || $0.id == id.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?")) }) {
                return choice.vision != true
            }
        }
        if chatRouting != "off" { return !catalog.contains { $0.vision == true && !routerExcluded.contains($0.id) } }
        return !catalog.contains { $0.id == model && $0.vision == true }
    }

    func loadPhoto(_ item: PhotosPickerItem) {
        let token = UUID()
        photoToken = token
        photoData = nil
        Task {
            defer { if photoToken == token { photoToken = nil } }
            guard let raw = try? await item.loadTransferable(type: Data.self),
                  raw.count <= 25 * 1024 * 1024, photoToken == token else {
                if photoToken == token { issue = String(localized: "Choose a readable photo up to 25 MB.") }
                return
            }
            let jpeg = await Task.detached(priority: .userInitiated) { () -> Data? in
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1024,
                    kCGImageSourceCreateThumbnailWithTransform: true
                ]
                guard let source = CGImageSourceCreateWithData(raw as CFData, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
                return UIImage(cgImage: image).jpegData(compressionQuality: 0.83)
            }.value
            guard photoToken == token else { return }
            guard let jpeg, jpeg.count <= 1_100_000 else {
                issue = String(localized: "Choose a readable photo up to 25 MB.")
                return
            }
            photoData = jpeg
        }
    }
}

struct ChatPhotoRow: View {
    @Environment(WorkspaceStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            if let data = store.photoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sent once. Photo not saved in history.").font(.caption).foregroundStyle(.secondary)
                    if store.photoBlocked {
                        Text("Check @mentions and model selection.").font(.caption)
                        
                        Menu("Choose a photo model") {
                            ForEach(store.catalog.filter { $0.vision == true }) { model in
                                Button(model.name) { store.chatRouting = "off"; store.model = model.id }
                            }
                        }.disabled(!store.catalog.contains { $0.vision == true })
                    }
                }
            } else { ProgressView() }
            Spacer()
            Button { store.clearPhoto() } label: {
                Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
            }.accessibilityLabel("Remove photo")
        }
    }
}
