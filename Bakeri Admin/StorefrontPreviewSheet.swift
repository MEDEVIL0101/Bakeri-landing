//
//  StorefrontPreviewSheet.swift
//  Bakeri Admin
//
//  A vendor's live storefront in a pane, opened from their slug in Users
//  (Harvey 2026-11-02). Phone / Desktop width, reload, open in browser.
//  Loads with ?self=1 so admin looks don't count in the vendor's Insights.
//

import SwiftUI
import WebKit

struct StorefrontPreviewSheet: View {
    let title: String
    let slug: String
    @Environment(\.dismiss) private var dismiss

    enum Width: String, CaseIterable { case phone = "Phone", desktop = "Desktop" }
    @State private var width: Width = .phone
    @State private var reloadToken = UUID()

    private var publicURL: URL { URL(string: "https://bakeriapp.com/\(slug)")! }
    private var viewURL: URL { URL(string: "https://bakeriapp.com/\(slug)?self=1")! }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.textPrimary).lineLimit(1)
                    Text("bakeriapp.com/\(slug)").font(.system(size: 11, design: .monospaced)).foregroundStyle(DS.textSecondary)
                        .textSelection(.enabled)
                }
                Spacer()
                Picker("Width", selection: $width) {
                    ForEach(Width.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 160)
                Button { reloadToken = UUID() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Reload")
                Link(destination: publicURL) { Image(systemName: "safari") }
                    .help("Open in browser")
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(DS.cardBg)
            Divider()

            ZStack {
                DS.pageBg
                StorefrontWebView(url: viewURL)
                    .id(reloadToken)
                    .frame(width: width == .phone ? 400 : nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: width == .phone ? 14 : 0))
                    .overlay(RoundedRectangle(cornerRadius: width == .phone ? 14 : 0)
                        .strokeBorder(DS.cardBorder, lineWidth: width == .phone ? 1 : 0))
                    .padding(width == .phone ? 16 : 0)
            }
        }
        .frame(minWidth: 820, idealWidth: 1100, minHeight: 700, idealHeight: 860)
    }
}

private struct StorefrontWebView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()   // no cookies/analytics ids kept between looks
        let view = WKWebView(frame: .zero, configuration: config)
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}
}
