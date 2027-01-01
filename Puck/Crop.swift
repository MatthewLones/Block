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
    let side: CGFloat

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

private struct PhotoDraft: Identifiable {
    let id = UUID()
    let image: UIImage
    let crop: Crop
}

private struct PhotoEditor: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    @State var crop: Crop
    var commit: (Crop) -> Void
    var body: some View {
        GeometryReader { bounds in
            VStack(spacing: 20) {
                HStack {
                    Button("Cancel") { dismiss() }.frame(minHeight: 44)
                    Spacer()
                    Button("Reset") { crop = Crop() }.foregroundStyle(Style.mint).frame(minHeight: 44)
                }
                Spacer(minLength: 0)
                Text("Move and scale").font(Style.heading(32))
                CropControl(image: image, crop: $crop,
                            side: min(380, bounds.size.width - 44, max(120, bounds.size.height - 310)))
                Spacer(minLength: 0)
                Action("Use photo", "checkmark") {
                    commit(crop.bounded(image.size))
                    dismiss()
                }
            }.padding(.horizontal, 20).padding(.bottom, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }.background(Style.ink.ignoresSafeArea()).preferredColorScheme(.dark)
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
    @State private var draft: PhotoDraft?
    @State private var changed = false
    @State private var error: String?
    @State private var loading = false
    @State private var deleting = false
    @State private var store = Friends.shared
    @State private var shareDays = false
    @State private var shareLive = false
    @State private var shareStats = false
    @State private var saving = false
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(spacing: 18) {
            PanelHeader(title: "Edit profile") { dismiss() }
            ScrollView {
                VStack(spacing: 16) {
                    if let photo {
                        CropImage(image: photo, crop: crop, side: 126).clipShape(Circle())
                            .overlay(Circle().stroke(.white.opacity(0.16)))
                    } else { Avatar(name: name, size: 126) }
                    HStack(spacing: 12) {
                        PhotosPicker(selection: $item, matching: .images) {
                            Label(photo == nil ? "Choose photo" : "Change photo", systemImage: "photo")
                                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 48).puckGlass()
                        }
                        if let photo {
                            Button { draft = PhotoDraft(image: photo, crop: crop) } label: {
                                Label("Adjust crop", systemImage: "crop").padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 48).puckGlass()
                            }
                        }
                    }.font(.subheadline.weight(.semibold)).buttonStyle(PuckPress()).disabled(loading)
                    if photo != nil {
                        Button("Remove photo") {
                            photo = nil; item = nil; crop = Crop(); changed = true
                        }.font(.footnote).foregroundStyle(.secondary).disabled(loading)
                    }
                    if loading { ProgressView() }
                    if let error { Text(error).font(.footnote).foregroundStyle(Style.mint) }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Display name").font(.subheadline).foregroundStyle(.secondary)
                        PuckField(placeholder: "Your name", value: $name)
                    }
                    if let handle = store.username {
                        HStack { Text("Username").foregroundStyle(.secondary); Spacer(); Text("@" + handle) }
                            .font(.subheadline)
                    }
                    if store.code != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle("Live focus status", isOn: $shareLive).tint(Style.mint).font(.headline)
                            Text("Show a dot to accepted friends while you’re focusing. It fades if Puck stops checking in.")
                                .font(.footnote).foregroundStyle(.secondary)
                            Divider().padding(.vertical, 6)
                            Toggle("Share daily activity", isOn: $shareDays).tint(Style.mint).font(.headline)
                            Text("Accepted friends can see 13 weeks of daily focus minutes. Apps and session times stay private.")
                                .font(.footnote).foregroundStyle(.secondary)
                            if shareDays {
                                Divider().padding(.vertical, 6)
                                Toggle("Share highlights", isOn: $shareStats).tint(Style.mint).font(.headline)
                                Text("Also share all-time totals, records and earned medals with accepted friends.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 8)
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
                saving = true
                Task {
                    defer { saving = false }
                    if shareLive != store.sharingLive, !(await store.setLive(shareLive, model: model)) {
                        error = store.message ?? "Couldn’t save live status. Please retry."
                        return
                    }
                    if (shareDays != store.sharing || (shareDays && shareStats) != store.sharingStats),
                       !(await store.setSharing(shareDays, highlights: shareDays && shareStats, model: model)) {
                        error = store.message ?? "Couldn’t confirm sharing. Please retry."
                        return
                    }
                    do {
                        if changed { try LocalProfile.shared.save(photo, crop: crop) }
                        saved = clean
                        Task { await store.update(model) }
                        dismiss()
                    } catch { self.error = "Couldn’t save the photo. Check your iPhone storage." }
                }
            }.disabled(store.busy || loading || (clean.isEmpty && store.enrolled) || clean.utf8.count > 256)
        }.padding(.horizontal, 20).padding(.bottom, 18)
            .disabled(saving).interactiveDismissDisabled(saving)
            .onAppear { shareDays = store.sharing; shareStats = store.sharingStats; shareLive = store.sharingLive }
            .fullScreenCover(item: $draft) { pending in
                PhotoEditor(image: pending.image, crop: pending.crop) { value in
                    photo = pending.image
                    crop = value
                    changed = true
                }
            }
            .task(id: item) {
                guard let item else { loading = false; return }
                loading = true
                error = nil
                do {
                    guard let data = try await item.loadTransferable(type: Data.self), let source = UIImage(data: data),
                          let reduced = await source.byPreparingThumbnail(ofSize: CGSize(width: 1440, height: 1440))
                    else { throw CocoaError(.fileReadCorruptFile) }
                    try Task.checkCancellation()
                    draft = PhotoDraft(image: reduced, crop: Crop())
                } catch { if !Task.isCancelled { self.error = "Couldn’t load this photo. Try another." } }
                if !Task.isCancelled { loading = false; self.item = nil }
            }
    }
}

extension View {
    @ViewBuilder func puckGlass() -> some View {
        if #available(iOS 26, *) {
            foregroundStyle(.white).contentShape(Capsule())
                .glassEffect(.regular.tint(.black.opacity(0.18)).interactive(), in: Capsule())
        } else {
            foregroundStyle(.white).background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.15))).contentShape(Capsule())
        }
    }
}
