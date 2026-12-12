import SwiftUI

/// Small colored pill showing a license's strictness category.
struct LicenseStrictnessPill: View {
    let strictness: LicenseStrictness
    var body: some View {
        Text(strictness.label)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(strictness.color.opacity(0.18)))
            .foregroundStyle(strictness.color)
    }
}

/// The popover card explaining one license.
struct LicenseInfoCard: View {
    let info: LicenseInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(info.name).font(.system(size: 13, weight: .semibold))
                LicenseStrictnessPill(strictness: info.strictness)
            }
            Text(info.summary)
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            licenseList(info.strictness.group == .shareAlike
                        ? "You can, in a project under a license that allows it" : "You can",
                        info.allowed, symbol: "checkmark.circle.fill", tint: .green)
            licenseList("You must", info.mustDo, symbol: "exclamationmark.circle.fill", tint: .orange)

            Divider()
            Text(info.takeaway)
                .font(.system(size: 11, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            Text("Plain-language summary, not legal advice.")
                .font(.system(size: 9)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(width: 320)
    }

    private func licenseList(_ title: String, _ items: [String], symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: symbol).font(.system(size: 9)).foregroundStyle(tint)
                        .padding(.top, 1)
                    Text(item).font(.system(size: 11))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// An ⓘ button next to a license that opens the explainer popover. An unrecognized
/// license gets a card that says to read the LICENSE file.
struct LicenseInfoButton: View {
    let license: String
    @State private var showing = false
    var body: some View {
        if let info = LicenseInfo.lookup(license) {
            Button { showing.toggle() } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(info.strictness == .noLicense ? "What does \(info.name.lowercased()) mean?"
                  : info.strictness == .unknown ? info.takeaway
                  : "What does the \(info.name) license allow?")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                LicenseInfoCard(info: info)
            }
        }
    }
}

/// Inspector caution shown (when enabled in Settings) for copyleft licenses, with a
/// "Details" button that opens the full explainer.
struct LicenseCautionBanner: View {
    let license: String
    @State private var showing = false
    var body: some View {
        if let info = LicenseInfo.lookup(license), info.strictness.requiresCaution {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(info.strictness.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LicenseGroup.cloneLine(for: license))
                        .font(.system(size: 11, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(info.takeaway)
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Details") { showing.toggle() }
                        .buttonStyle(.plain).font(.system(size: 10, weight: .medium))
                        .foregroundStyle(info.strictness.color)
                        .popover(isPresented: $showing, arrowEdge: .bottom) {
                            LicenseInfoCard(info: info)
                        }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(info.strictness.color.opacity(0.10)))
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = FlowResult(in: proposal.width ?? 0, subviews: subviews, spacing: spacing)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x,
                                       y: bounds.minY + result.positions[index].y),
                          proposal: .unspecified)
        }
    }

    struct FlowResult {
        var positions: [CGPoint] = []
        var size: CGSize = .zero

        init(in width: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var x: CGFloat = 0
            var y: CGFloat = 0
            var lineHeight: CGFloat = 0

            for subview in subviews {
                let s = subview.sizeThatFits(.unspecified)
                if x + s.width > width, x > 0 {
                    x = 0
                    y += lineHeight + spacing
                    lineHeight = 0
                }
                positions.append(CGPoint(x: x, y: y))
                x += s.width + spacing
                lineHeight = max(lineHeight, s.height)
            }

            size = CGSize(width: width, height: y + lineHeight)
        }
    }
}

extension ToolProject {
    /// No clear license in the four-group rule (LicenseGroup): none, one
    /// GitHub could not identify, or one reshelf does not know. The same test
    /// as fits and the clone question. Only repos with a GitHub link count:
    /// without one, an empty license just means "never checked". Drives the
    /// row's warning triangle.
    var hasNoClearLicense: Bool {
        guard !githubURL.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return LicenseGroup.of(license) == .noClearLicense
    }

    /// GitHub found no license, or one it couldn't identify (NOASSERTION /
    /// other): the narrow test behind Move Repos Without a License to Yard
    /// Sale, so a license reshelf simply does not know is never moved in bulk.
    var hasMissingLicense: Bool {
        guard !githubURL.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return FitFilters.hasNoClearLicense(license)
    }
}

