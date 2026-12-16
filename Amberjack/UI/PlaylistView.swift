import SwiftUI

struct PlaylistView: View {
    @Environment(\.skin) private var skin
    @Environment(PlayerModel.self) private var model
    @State private var selection: Set<Track.ID> = []

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(skin.stroke).frame(height: 1)
            header
            list
            footer
        }
        .background(skin.panel)
        .onChange(of: model.library.activeID) { selection = [] }
    }

    /// The name of the active playlist. Clicking it lists the others and the
    /// playlist commands.
    private var header: some View {
        HStack(spacing: 0) {
            Menu {
                PlaylistPicker(model: model)
                PlaylistActions(model: model)
            } label: {
                Text(model.library.active.name)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .focusable(false)
            .help("Choose, create, import or export a playlist")
            .accessibilityLabel("Playlist: \(model.library.active.name)")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(skin.background)
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(Array(model.playlist.tracks.enumerated()), id: \.element.id) { index, track in
                PlaylistRow(
                    number: index + 1,
                    track: track,
                    isCurrent: track.id == model.playlist.currentID,
                    isUnplayable: model.unplayable.contains(track.id)
                )
            }
            .onMove { model.moveTracks(fromOffsets: $0, toOffset: $1) }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 22)
        .frame(minHeight: 150, idealHeight: 240, maxHeight: .infinity)
        .contextMenu(forSelectionType: Track.ID.self) { ids in
            if let first = ids.first {
                Button("Play") { model.play(first) }
                Button("Show in Finder") { reveal(ids) }
                Divider()
                Button("Remove") { remove(ids) }
            }
        } primaryAction: { ids in
            if let first = ids.first { model.play(first) }
        }
        .onDeleteCommand { remove(selection) }
        .overlay {
            if model.playlist.isEmpty {
                Text("Drop audio files or folders here")
                    .font(.system(size: 12))
                    .foregroundStyle(skin.textDim)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 5) {
            Button { model.openFiles() } label: { Image(systemName: "plus") }
                .keyStyle()
                .help("Add files or folders")
                .accessibilityLabel("Add files or folders")
            Button { remove(selection) } label: { Image(systemName: "minus") }
                .keyStyle()
                .disabled(selection.isEmpty)
                .help("Remove selected tracks")
                .accessibilityLabel("Remove selected tracks")
            Button("CLEAR") { model.clearPlaylist(); selection = [] }
                .keyStyle()
                .disabled(model.playlist.isEmpty)
            Spacer()
            Text(summary)
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(skin.textDim)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(skin.background)
    }

    private var summary: String {
        let count = model.playlist.count
        return "\(count) \(count == 1 ? "track" : "tracks") · \(TimeFormat.clock(model.playlist.totalDuration))"
    }

    private func remove(_ ids: Set<Track.ID>) {
        model.remove(ids)
        selection.subtract(ids)
    }

    private func reveal(_ ids: Set<Track.ID>) {
        let urls = model.playlist.tracks.filter { ids.contains($0.id) }.map(\.url)
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }
}

private struct PlaylistRow: View {
    @Environment(\.skin) private var skin
    let number: Int
    let track: Track
    let isCurrent: Bool
    let isUnplayable: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text("\(number).")
                .monospacedDigit()
                .foregroundStyle(isCurrent ? skin.accent : skin.textDim)
                .frame(minWidth: 24, alignment: .trailing)
            Text(track.displayTitle)
                .lineLimit(1)
                .truncationMode(.tail)
                .strikethrough(isUnplayable)
                .foregroundStyle(isCurrent ? skin.accent : skin.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(track.duration.map(TimeFormat.clock) ?? "")
                .monospacedDigit()
                .foregroundStyle(isCurrent ? skin.accent : skin.textDim)
        }
        .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
        .opacity(isUnplayable ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// One entry per named playlist, with a tick on the active one.
struct PlaylistPicker: View {
    let model: PlayerModel

    var body: some View {
        Picker("Playlists", selection: Binding(
            get: { model.library.activeID },
            set: { model.switchPlaylist(to: $0) }
        )) {
            ForEach(model.library.playlists) { playlist in
                Text(playlist.name).tag(playlist.id)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// Create, rename, delete, import, export and the folder order. Used by the menu on the playlist
/// name; the Playlist menu in the menu bar has the same commands.
struct PlaylistActions: View {
    let model: PlayerModel

    var body: some View {
        Button("New Playlist…") { model.newPlaylist() }
        Button("Rename…") { model.renameActivePlaylist() }
        Button("Delete") { model.deleteActivePlaylist() }
            .disabled(!model.library.canDelete)
        Divider()
        Button("Import Playlist…") { model.importPlaylists() }
        Button("Export Playlist…") { model.exportPlaylist() }
            .disabled(model.playlist.isEmpty)
        Divider()
        Picker("Order Added Folders By", selection: Binding(
            get: { model.folderOrder },
            set: { model.folderOrder = $0 }
        )) {
            ForEach(FolderOrder.allCases) { order in
                Text(order.name).tag(order)
            }
        }
    }
}
