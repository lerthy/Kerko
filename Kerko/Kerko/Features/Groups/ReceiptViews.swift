import SwiftUI
#if canImport(PhotosUI)
import PhotosUI
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Shrinks a picked photo to a JPEG under ~1.5 MB (long side 1600 px) so uploads stay small and fast.
nonisolated enum ReceiptImage {
    static func jpeg(from data: Data) -> Data? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        let longSide = max(image.size.width, image.size.height)
        let scale = min(1, 1600 / max(longSide, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        for quality in [0.75, 0.6, 0.45, 0.3] as [CGFloat] {
            if let out = resized.jpegData(compressionQuality: quality), out.count <= 1_500_000 { return out }
        }
        return nil
        #else
        return nil
        #endif
    }
}

/// "Add a photo" row for forms: pick from the library, preview, remove. Hidden when the backend can't store photos.
struct ReceiptPicker: View {
    @Binding var jpeg: Data?
    /// A photo already attached on the server (when editing). Shown until a new one is picked.
    var existingPath: String?
    @Environment(AppEnvironment.self) private var environment
    #if canImport(PhotosUI)
    @State private var item: PhotosPickerItem?
    #endif
    @State private var failed = false

    var body: some View {
        if environment.receipts != nil {
            VStack(alignment: .leading, spacing: KSpacing.s) {
                Text("Photo (optional)").font(.kCaption).foregroundStyle(KColor.textSecondary)
                HStack(spacing: KSpacing.m) {
                    preview
                    #if canImport(PhotosUI)
                    PhotosPicker(selection: $item, matching: .images) {
                        Label(jpeg == nil && existingPath == nil ? "Add a photo" : "Change photo", systemImage: "photo.badge.plus")
                            .font(.kCallout.weight(.semibold))
                    }
                    #endif
                    Spacer()
                    if jpeg != nil {
                        Button { jpeg = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(KColor.textSecondary) }
                            .accessibilityLabel("Remove photo")
                    }
                }
                .padding(KSpacing.m)
                .background(KColor.surface, in: RoundedRectangle(cornerRadius: KRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: KRadius.control, style: .continuous).stroke(KColor.separator, lineWidth: 1))
                if failed { Text("That photo couldn't be used. Try another one.").font(.kCaption).foregroundStyle(KColor.danger) }
                Text("Your own upload, not checked by Kërko. Avoid photos with card numbers.").font(.kCaption).foregroundStyle(KColor.textSecondary)
            }
            #if canImport(PhotosUI)
            .onChange(of: item) { _, new in
                guard let new else { return }
                Task {
                    let data = try? await new.loadTransferable(type: Data.self)
                    let small = data.flatMap { ReceiptImage.jpeg(from: $0) }
                    failed = small == nil
                    if let small { jpeg = small }
                }
            }
            #endif
        }
    }

    @ViewBuilder private var preview: some View {
        #if canImport(UIKit)
        if let jpeg, let image = UIImage(data: jpeg) {
            Image(uiImage: image).resizable().scaledToFill().frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else if let existingPath {
            ReceiptThumbnail(path: existingPath, size: 52)
        }
        #endif
    }
}

/// A small picture loaded through a short-lived signed link; tap to see it large.
struct ReceiptThumbnail: View {
    let path: String
    var size: CGFloat = 44
    @Environment(AppEnvironment.self) private var environment
    @State private var url: URL?
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: {
                Image(systemName: "photo").foregroundStyle(KColor.textSecondary)
            }
            .frame(width: size, height: size)
            .background(KColor.surfaceRaised)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open photo")
        .task(id: path) { url = try? await environment.receipts?.receiptURL(path: path) }
        .sheet(isPresented: $showing) { ReceiptViewer(url: url) }
    }
}

struct ReceiptViewer: View {
    let url: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: { ProgressView() }
                    .frame(maxWidth: .infinity, minHeight: 300)
            }
            .navigationTitle("Photo")
            .kInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
