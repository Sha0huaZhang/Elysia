import SwiftUI

/// Rename a song's title inside Elysia only.
struct SongRenameSheet: View {
    let song: Song
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @State private var name: String
    @FocusState private var isFocused: Bool

    init(song: Song, onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.song = song
        self.onSave = onSave
        self.onCancel = onCancel
        _name = State(initialValue: song.title)
    }

    private var trimmed: String {
        LibraryLimits.normalized(name, limit: LibraryLimits.trackTitle)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("songs.rename.title")
                    .font(.headline)
                Text(song.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)

            Divider()

            TextField("songs.rename.placeholder", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onSubmit(save)
                .onChange(of: name) { newValue in
                    if newValue.count > LibraryLimits.trackTitle {
                        name = String(newValue.prefix(LibraryLimits.trackTitle))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)

            Text("songs.rename.hint")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 18)

            Divider()

            HStack {
                Spacer()
                Button("common.cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("playlists.confirm", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty)
            }
            .padding(16)
        }
        .frame(width: 380)
        .onAppear { isFocused = true }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        onSave(trimmed)
    }
}
