import SwiftUI

/// The catalogue of measurement programs, grouped by application area.
struct ProgramsView: View {
    @Binding var selection: AppTab

    var body: some View {
        List {
            ForEach(ProgramArea.allCases) { area in
                Section {
                    ForEach(ProgramCatalog.programs(in: area)) { program in
                        NavigationLink {
                            ProgramDetailView(program: program, selection: $selection)
                        } label: {
                            ProgramRow(program: program)
                        }
                    }
                } header: {
                    Label(area.title, systemImage: area.symbol)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Measurement programs")
    }
}

/// One row of the catalogue.
private struct ProgramRow: View {
    let program: MeasurementProgram

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(program.title)
                Text(program.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            if !program.isAvailable {
                Text("Soon")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Details of one program; a program that can run already offers the
/// instrument picker.
struct ProgramDetailView: View {
    let program: MeasurementProgram
    @Binding var selection: AppTab

    var body: some View {
        List {
            Section("Program") {
                LabeledContent("Area", value: program.area.title)
                Text(program.summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Instrument") {
                if program.isAvailable {
                    Button {
                        selection = .devices
                    } label: {
                        Label("Choose a measuring instrument", systemImage: "antenna.radiowaves.left.and.right")
                    }
                } else {
                    Text("This program is not implemented yet.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(program.title)
    }
}
