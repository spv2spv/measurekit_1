import MeasureKitCore
import SwiftUI

/// One TJF file of a recording and the probe it belongs to.
private struct TJFShare: Identifiable {
    let id: String
    let url: URL
    let label: String
}

/// The files that can be shared out of a recording.
private struct ExportFiles {
    /// One document per probe: the schema has one device per document.
    let tjfFiles: [TJFShare]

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
            recordingSection
            instrumentsSection
            samplesSection
            exportSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(recording.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            exports = makeExportFiles()
        }
    }

    // MARK: - Sections

    private var recordingSection: some View {
        Section("Recording") {
            LabeledContent("Title", value: recording.title)
            LabeledContent("Instruments", value: "\(recording.probeIdentities.count)")
            LabeledContent("Started", value: Formatting.timestamp(recording.startedAt))
            LabeledContent("Samples", value: "\(recording.samples.count)")
            LabeledContent("Channels", value: "\(recording.channelKeys.count)")
        }
    }

    private var instrumentsSection: some View {
        Section("Instruments") {
            ForEach(recording.probeIdentities) { probe in
                VStack(alignment: .leading, spacing: 4) {
                    Text(probe.instrument.displayName)
                        .font(.headline)

                    Text(probe.shortLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if let firmware = probe.instrument.firmwareVersion {
                        Text("Firmware \(firmware)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text("\(recording.sampleCount(for: channelProbeID(for: probe))) samples"
                         + " · \(recording.channelKeys(for: channelProbeID(for: probe)).count) channels")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var samplesSection: some View {
        Section("Samples") {
            if recording.samples.isEmpty {
                Text("The recording does not contain any sample.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(recording.samples) { sample in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Formatting.timestamp(sample.timestamp)
                             + " · \(probeLabel(for: sample.probeID))")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        ForEach(recording.channelKeys(for: sample.probeID), id: \.self) { key in
                            HStack {
                                Text(channelName(for: key))
                                    .font(.subheadline)
                                Spacer()
                                Text(valueText(for: key, in: sample))
                                    .font(.subheadline)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var exportSection: some View {
        Section("Export") {
            if let exports {
                ForEach(exports.tjfFiles) { file in
                    ShareLink(item: file.url) {
                        Label("Share the TJF file — \(file.label)", systemImage: "curlybraces")
                    }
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

    // MARK: - Helpers

    /// Probe id used by the channel keys of a displayed identity.
    ///
    /// A legacy recording has no stored probes; its channels have `nil` as the
    /// key prefix even though the instrument is shown as one identity.
    private func channelProbeID(for probe: ProbeIdentity) -> String? {
        recording.probes.isEmpty ? nil : probe.id
    }

    /// The name of a channel, taken from the registry of its probe.
    private func channelName(for key: ChannelKey) -> String {
        descriptor(for: key).name
    }

    /// The unit of a channel.
    private func channelUnit(for key: ChannelKey) -> String {
        descriptor(for: key).unit
    }

    private func descriptor(for key: ChannelKey) -> TestoChannelDescriptor {
        let probe = recording.probeIdentity(for: key.probeID)
        if let known = model.registry.descriptor(
            forChannelId: key.channelId,
            modelIdentifier: probe.instrument.modelIdentifier
        ) {
            return known
        }
        if let label = recording.samples.lazy
            .filter({ $0.probeID == key.probeID })
            .compactMap({ $0.readings.first { $0.channelId == key.channelId }?.label })
            .first {
            return TestoChannelDescriptor(
                channelId: key.channelId,
                name: label,
                unit: TestoPropertyChannel.unit(for: label),
                quantity: TestoPropertyChannel.quantity(for: label)
            )
        }
        return TestoChannelRegistry.fallbackDescriptor(forChannelId: key.channelId)
    }

    /// The compact label of the probe that sent a sample.
    private func probeLabel(for probeID: String?) -> String {
        recording.probeIdentity(for: probeID).shortLabel
    }

    /// The formatted value of a channel inside a sample of the same probe.
    private func valueText(for key: ChannelKey, in sample: MeasurementSample) -> String {
        guard let reading = recording.reading(for: key, in: sample), reading.hasValue else {
            return "—"
        }
        return Formatting.value(reading.value, unit: channelUnit(for: key))
    }

    /// Writes the export files into the temporary directory of the system.
    private func makeExportFiles() -> ExportFiles? {
        let directory = FileManager.default.temporaryDirectory
        let base = fileNameBase

        let documents = TJFExporter().exportFiles(recording: recording, registry: model.registry)
        guard !documents.isEmpty else { return nil }

        var tjfFiles: [TJFShare] = []
        for document in documents {
            let suffix = documents.count == 1 ? "" : "-\(sanitized(document.probeLabel))"
            let url = directory.appendingPathComponent("\(base)\(suffix).tjf")
            do {
                try document.data.write(to: url, options: .atomic)
            } catch {
                return nil
            }
            tjfFiles.append(TJFShare(id: url.path, url: url, label: document.probeLabel))
        }

        let csvURL = directory.appendingPathComponent("\(base).csv")
        let csvText = CSVExporter().export(recording: recording, registry: model.registry)
        do {
            try csvText.write(to: csvURL, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }

        // The PDF is a convenience: the TJF and CSV exports stay available when
        // the report cannot be built.
        let pdfURL = directory.appendingPathComponent("\(base).pdf")
        var reportURL: URL?
        if let pdfData = PDFReport.make(recording: recording, registry: model.registry) {
            do {
                try pdfData.write(to: pdfURL, options: .atomic)
                reportURL = pdfURL
            } catch {
                reportURL = nil
            }
        }

        return ExportFiles(tjfFiles: tjfFiles, csvURL: csvURL, pdfURL: reportURL)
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

    /// Turns a probe label into a part of a file name.
    private func sanitized(_ label: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = label.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : Character("-") }
            .reduce(into: "") { $0.append($1) }
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return cleaned.isEmpty ? "probe" : cleaned
    }
}
