import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var m = model
        Form {
            Section("Nommage des fichiers") {
                TemplateField(title: "Album", text: $m.settings.template.album)
                TemplateField(title: "Compilation", text: $m.settings.template.compilation)
                TemplateField(title: "Piste seule", text: $m.settings.template.single)
                Text("Jetons : {albumartist} {artist} {album} {year} {genre} {title} {track:02} {disc?} {disctotal} {tracktotal} · [ … ] = groupe optionnel")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Valeurs par défaut") { model.settings.template = .default }
            }
            Section("Tags et pochette") {
                Picker("Version ID3", selection: $m.settings.id3Version) {
                    Text("ID3v2.3 (UTF-16, recommandé)").tag(ID3Version.v23)
                    Text("ID3v2.4 (UTF-8)").tag(ID3Version.v24)
                }
                Picker("Taille de la pochette", selection: $m.settings.coverResize) {
                    Text("Originale").tag(CoverResize.original)
                    Text("1000 px max").tag(CoverResize.maxPixels(1000))
                    Text("600 px max").tag(CoverResize.maxPixels(600))
                }
                Toggle("Copier cover.jpg dans le dossier de sortie", isOn: $m.settings.copyCoverToFolder)
            }
            Section("Divers") {
                Toggle("Autoriser la recherche en ligne (MusicBrainz)", isOn: $m.settings.onlineEnabled)
                Toggle("Écraser les fichiers existants", isOn: $m.settings.overwriteExisting)
                Picker("FLAC corrompu", selection: Binding(get: { m.settings.corruptionPolicy ?? .fail },
                                                           set: { m.settings.corruptionPolicy = $0 })) {
                    Text("Refuser le fichier").tag(CorruptionPolicy.fail)
                    Text("Supprimer les passages corrompus").tag(CorruptionPolicy.cut)
                    Text("Remplacer par du silence").tag(CorruptionPolicy.silence)
                }
            }
        }
        .formStyle(.grouped).frame(width: 560, height: 480)
    }
}

struct TemplateField: View {
    let title: String
    @Binding var text: String
    var body: some View {
        let errs = PathBuilder().validate(template: text)
        VStack(alignment: .leading) {
            TextField(title, text: $text).font(.body.monospaced())
            if let e = errs.first { Text(e).font(.caption).foregroundStyle(.red) }
        }
    }
}
