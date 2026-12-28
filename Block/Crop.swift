import SwiftUI
import PhotosUI

struct Crop: Codable {
    var zoom: CGFloat = 1
    var x: CGFloat = 0
    var y: CGFloat = 0

    // Coordinates are fractions of the square crop, independent of screen and export sizes.
    func bounded(_ size: CGSize) -> Self {
        let z = min(5, max(1, zoom))
        let factor = z / max(1, min(size.width, size.height))
        let limitX = max(0, (size.width * factor - 1) / 2)
        let limitY = max(0, (size.height * factor - 1) / 2)
        return Self(zoom: z, x: min(limitX, max(-limitX, x)), y: min(limitY, max(-limitY, y)))
    }
}

struct CropImage: View {
    let image: UIImage
    let crop: Crop
    let side: CGFloat
    var body: some View {
        let value = crop.bounded(image.size)
        let scale = value.zoom * side / max(1,min(image.size.width,image.size.height))
        Image(uiImage: image).resizable()
            .frame(width: image.size.width * scale, height: image.size.height * scale)
            .offset(x: value.x * side, y: value.y * side)
            .frame(width: side, height: side).clipped()
    }
}

private struct CropControl: View {
    let image: UIImage
    @Binding var crop: Crop
    @GestureState private var factor: CGFloat = 1
    @GestureState private var drag = CGSize.zero
    private let side: CGFloat = 204

    var body: some View {
        let preview = Crop(zoom: crop.zoom * factor, x: crop.x + drag.width / side, y: crop.y + drag.height / side)
        let pan = DragGesture(minimumDistance: 2)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { end in
                crop.x += end.translation.width / side
                crop.y += end.translation.height / side
                crop = crop.bounded(image.size)
            }
        let pinch = MagnifyGesture()
            .updating($factor) { value, state, _ in state = value.magnification }
            .onEnded { end in
                crop.zoom *= end.magnification
                crop = crop.bounded(image.size)
            }
        VStack(spacing: 12) {
            CropImage(image: image, crop: preview, side: side).clipShape(Circle())
                .overlay(Circle().stroke(.white.opacity(0.32), lineWidth: 1))
                .contentShape(Circle()).gesture(pinch.simultaneously(with: pan))
                .accessibilityLabel("Position photo")
            HStack {
                Image(systemName: "minus.magnifyingglass")
                Slider(value: Binding(get: { crop.zoom }, set: { zoom in
                    crop.zoom = zoom
                    crop = crop.bounded(image.size)
                }), in: 1...5).tint(Style.mint).accessibilityLabel("Photo zoom")
                Image(systemName: "plus.magnifyingglass")
            }.foregroundStyle(.secondary).padding(.horizontal, 18)
        }
    }
}

struct EditProfile: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("profileName") private var saved = ""
    @State var name: String
    @State var photo: UIImage?
    @State var crop: Crop
    @State private var item: PhotosPickerItem?
    @State private var error: String?
    @State private var loading = false
    @State private var deleting = false
    @State private var store = Friends.shared
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(spacing: 18) {
            PanelHeader(title: "Edit profile") { dismiss() }
            ScrollView {
                VStack(spacing: 16) {
                    if let photo { CropControl(image: photo, crop: $crop) }
                    HStack(spacing: 22) {
                        PhotosPicker(selection: $item, matching: .images) {
                            VStack(spacing: 10) {
                                if photo == nil { Avatar(name: name, size: 114) }
                                Label(photo == nil ? "Choose photo" : "Change photo", systemImage: "camera.fill")
                                    .foregroundStyle(Style.mint).frame(minHeight: 44)
                            }
                        }.buttonStyle(BlockPress())
                        if photo != nil {
                            Button("Remove") { photo = nil; item = nil; crop = Crop() }.foregroundStyle(.secondary)
                        }
                    }
                    if loading { ProgressView() }
                    if let error { Text(error).font(.footnote).foregroundStyle(Style.mint) }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Display name").font(.subheadline).foregroundStyle(.secondary)
                        BlockField(placeholder: "Your name", value: $name)
                    }
                    if store.enrolled {
                        if deleting {
                            Text("Remove your online profile and all friendships? Your sessions stay here.")
                                .font(.subheadline).foregroundStyle(.secondary)
                            HStack {
                                Button("Cancel") { deleting = false }
                                Spacer()
                                Button("Delete permanently", role: .destructive) {
                                    Task {
                                        if await store.erase() { dismiss() }
                                        else { error = "Connect to the internet and try again." }
                                    }
                                }
                            }.frame(minHeight: 44)
                        } else {
                            Button("Delete Friends profile") { deleting = true }
                                .foregroundStyle(.secondary).font(.footnote).frame(minHeight: 44)
                        }
                    }
                }.padding(.top, 10)
            }.scrollDismissesKeyboard(.interactively)
            Action("Save changes", "checkmark") {
                do {
                    try LocalProfile.shared.save(photo, crop: crop)
                    saved = clean
                    Task { await store.update(model) }
                    dismiss()
                } catch { self.error = "Couldn’t save the photo. Check your iPhone storage." }
            }.disabled(loading || (clean.isEmpty && store.enrolled) || clean.utf8.count > 256)
        }.padding(.horizontal, 20).padding(.bottom, 18)
            .task(id: item) {
                guard let item else { loading = false; return }
                loading = true
                error = nil
                do {
                    guard let data = try await item.loadTransferable(type: Data.self), let source = UIImage(data: data),
                          let reduced = await source.byPreparingThumbnail(ofSize: CGSize(width: 1440, height: 1440))
                    else { throw CocoaError(.fileReadCorruptFile) }
                    try Task.checkCancellation()
                    crop = Crop()
                    photo = reduced
                } catch { if !Task.isCancelled { self.error = "Couldn’t load this photo. Try another." } }
                if !Task.isCancelled { loading = false }
            }
    }
}
