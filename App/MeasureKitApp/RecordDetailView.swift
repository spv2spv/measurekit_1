import MeasureKitCore
import SwiftUI

/// The files that can be shared out of a recording.
private struct ExportFiles {
    /// The recording in the Testo JSON format.
    let tjfURL: URL

    /// The recording as a comma separated table.
    let csvURL: URL

    /// A printable PDF report, when one could be built.
    let pdfURL: URL?
}

/// Shows the samples of a single recording and offers the export formats.
struct RecordDetailView: View {
    @EnvironmentObject private var model: AppModel

    /// The recording that is shown.
    let recording: MeasurementRecording

    /// The prepared export files, written into the temporary directory.
    @State private var exports: ExportFiles?

    var body: some View {
        List {
            Section("Recording") {
                LabeledContent("Title", value: recording.title)
                LabeledContent("Instrument", value: recording.instrument.displayName)
                LabeledContent("Model", value: recording.instrument.modelIdentifier)

                if let serialNumber = recording.instrument.serialNumber {
                    LabeledContent("Serial number", value: serialNumber)
                }

                LabeledContent("Started", value: Formatting.timestamp(recording.startedAt))
                LabeledContent("Samples", value: "\(recording.samples.count)")
                LabeledContent("Channels", value: "\(recording.channelIds.count)")
            }

            Section("Samples") {
                if recording.samples.isEmpty {
                    Text("The recording does not contain any sample.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(recording.samples) { sample in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(Formatting.timestamp(sample.timestamp))
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            ForEach(channelIds, id: \.self) { channelId in
                                HStack {
                                    Text(channelName(for: channelId))
                                        .font(.subheadline)
                                    Spacer()
                                    Text(valueText(for: channelId, in: sample))
                                        .font(.subheadline)
                                        .monospacedDigit()
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section("Export") {
                if let exports {
                    ShareLink(item: exports.tjfURL) {
                        Label("Share the TJF file", systemImage: "curlybraces")
                    }

                    ShareLink(item: exports.csvURL) {
                        Label("Share the CSV file", systemImage: "tablecells")
                    }

                    if let pdfURL = exports.pdfURL {
                        ShareLink(item: pdfURL) {
                            Label("Share the PDF report", systemImage: "doc.richtext")
                        }
                    }

                    Text("The files are written into the temporary directory of the system and are removed by iOS when it needs the space.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("The export files could not be prepared.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(recording.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            exports = makeExportFiles()
        }
    }

    // MARK: - Helpers

    /// The channels of the recording, in the order they appear.
    private var channelIds: [UInt32] {
        recording.channelIds
    }

    /// The name of a channel, taken from the registry.
    private func channelName(for channelId: UInt32) -> String {
        let modelIdentifier = recording.instrument.modelIdentifier
        let descriptor = model.registry.descriptor(forChannelId: channelId, modelIdentifier: modelIdentifier)
            ?? TestoChannelRegistry.fallbackDescriptor(forChannelId: channelId)
        return descriptor.name
    }

    /// The formatted value of a channel inside a sample.
    private func valueText(for channelId: UInt32, in sample: MeasurementSample) -> String {
        guard let reading = sample.readings.first(where: { $0.channelId == channelId }), reading.hasValue else {
            return "—"
        }

        let modelIdentifier = recording.instrument.modelIdentifier
        let unit = model.registry.descriptor(forChannelId: channelId, modelIdentifier: modelIdentifier)?.unit ?? ""
        return Formatting.value(reading.value, unit: unit)
    }

    /// Writes the export files into the temporary directory of the system.
    private func makeExportFiles() -> ExportFiles? {
        let directory = FileManager.default.temporaryDirectory
        let base = fileNameBase

        let tjfURL = directory.appendingPathComponent("\(base).tjf")
        let csvURL = directory.appendingPathComponent("\(base).csv")
        let pdfURL = directory.appendingPathComponent("\(base).pdf")

        let tjfData = TJFExporter().export(recording: recording, registry: model.registry)
        guard !tjfData.isEmpty else { return nil }
        do {
            try tjfData.write(to: tjfURL, options: .atomic)
        } catch {
            return nil
        }

        let csvText = CSVExporter().export(recording: recording, registry: model.registry)
        do {
            try csvText.write(to: csvURL, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }

        // The PDF is a convenience: the TJF and CSV exports stay available when
        // the report cannot be built.
        var reportURL: URL?
        if let pdfData = PDFReport.make(recording: recording, registry: model.registry) {
            do {
                try pdfData.write(to: pdfURL, options: .atomic)
                reportURL = pdfURL
            } catch {
                reportURL = nil
            }
        }

        return ExportFiles(tjfURL: tjfURL, csvURL: csvURL, pdfURL: reportURL)
    }

    /// The file name of the exports, built from the title of the recording.
    private var fileNameBase: String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = recording.title.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : Character("-") }
            .reduce(into: "") { $0.append($1) }
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))

        let name = cleaned.isEmpty ? "recording" : cleaned
        return "\(name)-\(recording.id.uuidString.prefix(8))"
    }
}
