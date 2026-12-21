import SwiftUI

/// Rename a song's title in Apple Music.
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
                .padding(20)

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

/// Editable fields for a song. Applied to the track in Apple Music.
struct SongMetadataEdit: Equatable {
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var trackNumber: String
    var discNumber: String

    init(song: Song) {
        title = song.title
        artist = song.artist
        album = song.album
        albumArtist = song.albumArtist
        trackNumber = song.trackNumber > 0 ? String(song.trackNumber) : ""
        discNumber = song.discNumber > 0 ? String(song.discNumber) : ""
    }

    var trimmedTitle: String {
        LibraryLimits.normalized(title, limit: LibraryLimits.trackTitle)
    }

    var parsedTrackNumber: Int? {
        Int(trackNumber.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var parsedDiscNumber: Int? {
        Int(discNumber.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func normalized() -> SongMetadataEdit {
        var copy = self
        copy.title = LibraryLimits.normalized(title, limit: LibraryLimits.trackTitle)
        copy.artist = LibraryLimits.normalized(artist, limit: LibraryLimits.trackArtist)
        copy.album = LibraryLimits.normalized(album, limit: LibraryLimits.trackAlbum)
        copy.albumArtist = LibraryLimits.normalized(albumArtist, limit: LibraryLimits.trackArtist)
        return copy
    }
}

struct SongMetadataEditorSheet: View {
    let song: Song
    let onSave: (SongMetadataEdit) -> Void
    let onCancel: () -> Void

    @State private var edit: SongMetadataEdit

    init(
        song: Song,
        onSave: @escaping (SongMetadataEdit) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.song = song
        self.onSave = onSave
        self.onCancel = onCancel
        _edit = State(initialValue: SongMetadataEdit(song: song))
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("metadata.title")
                    .font(.headline)
                Text(song.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                field("import.name", text: $edit.title, limit: LibraryLimits.trackTitle)
                field("import.artist", text: $edit.artist, limit: LibraryLimits.trackArtist)
                field("import.album", text: $edit.album, limit: LibraryLimits.trackAlbum)
                field("import.albumArtist", text: $edit.albumArtist, limit: LibraryLimits.trackArtist)

                HStack(spacing: 12) {
                    numberField("import.trackNumber", text: $edit.trackNumber)
                    numberField("import.discNumber", text: $edit.discNumber)
                }

                Text("metadata.appleMusicNote")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)

            Divider()

            HStack {
                Spacer()
                Button("common.cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("playlists.confirm", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(edit.trimmedTitle.isEmpty)
            }
            .padding(16)
        }
        .frame(width: 520)
    }

    private func field(
        _ title: LocalizedStringKey,
        text: Binding<String>,
        limit: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
                .onChange(of: text.wrappedValue) { newValue in
                    if newValue.count > limit {
                        text.wrappedValue = String(newValue.prefix(limit))
                    }
                }
        }
    }

    private func numberField(
        _ title: LocalizedStringKey,
        text: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func save() {
        guard !edit.trimmedTitle.isEmpty else { return }
        onSave(edit.normalized())
    }
}
