import SwiftUI
import AppKit

struct AlbumEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let albumID: UUID
    @State private var original: Album?

    private var album: Album { model.albums.first { $0.id == albumID } ?? Album(title: "", albumArtist: "", tracks: []) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Aperçu de l’album").font(.title3.bold())
            HStack(alignment: .top, spacing: 14) {
                VStack {
                    CoverThumb(cover: album.cover, size: 110)
                    Button("Changer…") { pickCover() }
                }
                Form {
                    TextField("Titre", text: Binding(get: { album.title }, set: { v in edit { $0.title = v; for i in $0.tracks.indices { $0.tracks[i].album = v } } }))
                    TextField("Artiste de l’album", text: Binding(get: { album.albumArtist }, set: { v in edit { $0.albumArtist = v; for i in $0.tracks.indices { $0.tracks[i].albumArtist = v } } }))
                    TextField("Année", text: Binding(get: { album.year.map(String.init) ?? "" }, set: { v in edit { $0.year = Int(v); for i in $0.tracks.indices { $0.tracks[i].year = Int(v) } } }))
                    TextField("Genre", text: Binding(get: { album.tracks.first?.genre ?? "" }, set: { v in edit { for i in $0.tracks.indices { $0.tracks[i].genre = v.isEmpty ? nil : v } } }))
                    Toggle("Compilation", isOn: Binding(get: { album.isCompilation }, set: { v in edit { $0.isCompilation = v; for i in $0.tracks.indices { $0.tracks[i].isCompilation = v } } }))
                }
            }
            List {
                ForEach(album.tracks) { t in
                    HStack {
                        Text(t.trackNumber.map { String(format: "%02d", $0) } ?? "--").monospacedDigit().foregroundStyle(.secondary).frame(width: 24)
                        TextField("Titre", text: Binding(get: { t.title }, set: { v in edit { if let i = $0.tracks.firstIndex(where: { $0.id == t.id }) { $0.tracks[i].title = v } } }))
                        TextField("Artiste", text: Binding(get: { t.artist }, set: { v in edit { if let i = $0.tracks.firstIndex(where: { $0.id == t.id }) { $0.tracks[i].artist = v } } }))
                        Text(Estimate.time(t.duration)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }.frame(minHeight: 160)
            Text(model.outputPreview(for: album)).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            HStack {
                Button("Rechercher en ligne…") { dismiss(); DispatchQueue.main.async { model.onlineAlbumID = albumID } }
                Button("Rétablir") { if let o = original { model.updateAlbum(albumID) { $0 = o } } }
                Spacer()
                Button("Terminé") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(18).frame(width: 600, height: 520)
        .onAppear { original = album }
    }

    private func edit(_ f: @escaping (inout Album) -> Void) { model.updateAlbum(albumID, f) }

    private func pickCover() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.jpeg, .png]; p.allowsMultipleSelection = false
        if p.runModal() == .OK, let u = p.url { model.setCover(albumID: albumID, url: u) }
    }
}
