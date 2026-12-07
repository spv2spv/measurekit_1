import SwiftUI

/// Lists every stored recording.
struct RecordsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                if model.recordings.isEmpty {
                    Section {
                        Text("No recording has been stored yet. Start a recording on the live screen of a connected instrument.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach(model.recordings) { recording in
                            NavigationLink {
                                RecordDetailView(recording: recording)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(recording.title)
                                        .font(.headline)

                                    Text(recording.probeSummary)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)

                                    Text("\(Formatting.timestamp(recording.startedAt))"
                                         + " · \(recording.samples.count) samples"
                                         + " · \(recording.channelKeys.count) channels")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    model.delete(recording)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } footer: {
                        Text("Swipe a recording to the left to delete it.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Records")
            .toolbar {
                if !model.recordings.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(role: .destructive) {
                            model.removeAllRecordings()
                        } label: {
                            Label("Delete all", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }
}
