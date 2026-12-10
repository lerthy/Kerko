import SwiftUI

/// Share a request: link, QR code, copy, and the native share sheet (WhatsApp, Viber, SMS, …).
struct ShareRequestView: View {
    let request: PaymentRequest
    var isJustCreated = false
    var notice: String? = nil

    @Environment(AppEnvironment.self) private var environment
    @Environment(AppRouter.self) private var router
    @State private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var qr: CGImage?

    private var url: URL { environment.links.link(forToken: request.publicToken) }
    private var message: String {
        request.description.isEmpty
            ? loc("Please pay \(request.amount.formatted) to \(request.recipientName) via Kërko:")
            : loc("Please pay \(request.amount.formatted) to \(request.recipientName) for \(request.description) via Kërko:")
    }

    var body: some View {
        KScreen {
            ScrollView {
                VStack(spacing: KSpacing.xl) {
                    if isJustCreated {
                        VStack(spacing: KSpacing.s) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(KBrand.mint)
                                .symbolEffect(.bounce, value: qr != nil)
                                .accessibilityHidden(true)
                            Text("Request created").font(.kTitle).foregroundStyle(.white)
                            Text(request.amount.formatted).font(.kAmount(.largeTitle)).foregroundStyle(.white)
                            Text(verbatim: request.reference).font(.kCaption).foregroundStyle(.white.opacity(0.65))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, KSpacing.xl)
                        .kNavyCard()
                        .kAppear(0)
                        .padding(.top, KSpacing.s)
                    }

                    if let notice { ErrorBanner(message: notice) }

                    KCard {
                        VStack(spacing: KSpacing.l) {
                            if let qr {
                                Image(cgImage: qr, label: "QR code for the payment link")
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 200, height: 200)
                                    .padding(KSpacing.m)
                                    .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .accessibilityLabel("QR code. Scan to open the payment link.")
                            }
                            Text(url.absoluteString)
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(KColor.textSecondary)
                                .multilineTextAlignment(.center)
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    VStack(spacing: KSpacing.m) {
                        ShareLink(item: url, subject: Text("Payment request"), message: Text(message)) {
                            Label("Share link", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.kPrimary)

                        Button {
                            Pasteboard.copy(url.absoluteString)
                            kWithAnimation(reduceMotion: reduceMotion) { copied = true }
                            Haptics.tap()
                            Task { try? await Task.sleep(for: .seconds(2)); kWithAnimation(reduceMotion: reduceMotion) { copied = false } }
                        } label: {
                            Label(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.kSecondary)
                    }

                    if environment.configuration.publicBaseURL == AppConfiguration.placeholderPublicBaseURL {
                        Label("This link uses a placeholder domain and won't open in a browser until the web checkout is deployed. To try the payer side, use \"Open as payer\" on the request's page.", systemImage: "info.circle")
                            .font(.kCaption).foregroundStyle(KColor.textSecondary)
                    }
                }
                .padding(.horizontal, KSpacing.screenMargin)
                .padding(.bottom, KSpacing.xl)
            }
        }
        .navigationTitle("Share")
        .kInlineNavigationTitle()
        .toolbar {
            if isJustCreated {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { router.showingCreate = false }
                }
            }
        }
        .task { qr = QRCodeGenerator.cgImage(for: url.absoluteString) }
    }
}
