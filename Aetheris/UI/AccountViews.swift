import SwiftUI
import WebKit

// MARK: - Carrito

struct CartView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @State private var code = ""
    @State private var showCode = false

    var body: some View {
        let variants = Dictionary(store.products.flatMap { p in p.variants.map { ($0.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let unavailable = Set(store.cart.filter { !(variants[$0.variantId]?.available ?? store.products.isEmpty) }.map(\.variantId))
        let total = store.cart.reduce(0) { $0 + (variants[$1.variantId]?.price ?? $1.price) * Double($1.qty) }

        Group {
            if store.cart.isEmpty {
                VStack(alignment: .leading) {
                    Text("Carrito").font(F.display).foregroundStyle(Color.ink).padding(.horizontal, 20).padding(.top, 12)
                    EmptyStateView(icon: "bag", title: "Tu carrito está vacío", text: "Descubre nuestros quemadores, melts y experiencias aromáticas.",
                                   action: "Ir a la tienda") { router.go(.home) }.padding(.top, 40)
                    Spacer()
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Carrito").font(F.display).foregroundStyle(Color.ink).padding(.top, 12)
                        Text("\(store.cart.reduce(0) { $0 + $1.qty }) artículos").font(F.small).foregroundStyle(Color.ink.opacity(0.6))
                        if !unavailable.isEmpty {
                            Label("Algún producto se ha agotado. Quítalo para continuar.", systemImage: "exclamationmark.triangle.fill")
                                .font(F.small).foregroundStyle(Color.saleRed).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.saleRed.opacity(0.12))).padding(.top, 14)
                        }
                        ForEach(store.cart) { line in
                            CartRow(line: line, price: variants[line.variantId]?.price ?? line.price, unavailable: unavailable.contains(line.variantId))
                            Rectangle().fill(Color.tan.opacity(0.25)).frame(height: 1)
                        }
                        Button { withAnimation { showCode.toggle() } } label: {
                            Label(code.isEmpty ? "¿Tienes un código de descuento?" : "Código: \(code.uppercased())", systemImage: "tag.fill")
                                .font(F.regular(14.5)).foregroundStyle(Color.brown).padding(.vertical, 8)
                        }.padding(.top, 16)
                        if showCode {
                            TextField("Escribe tu código", text: $code).font(F.body).textInputAutocapitalization(.characters).autocorrectionDisabled()
                                .padding(.horizontal, 18).frame(height: 50).liquidGlass(Capsule(), interactive: true)
                            if !code.isEmpty { Text("Se aplicará en el pago.").font(F.small).foregroundStyle(Color.ink.opacity(0.6)).padding(.top, 6) }
                        }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack { Text("Subtotal").font(F.title); Spacer(); Text(euros(total)).font(F.section) }.foregroundStyle(Color.ink)
                        Text("Envío e impuestos se calculan al pagar.").font(F.small).foregroundStyle(Color.ink.opacity(0.6))
                        PillButton(text: "Finalizar compra", icon: "lock.fill", enabled: unavailable.isEmpty) {
                            if let u = Links.checkoutURL(store.cart, discount: code) { router.push(.web(u, "Pago seguro")) }
                        }.padding(.top, 14)
                        Text("Pago seguro con el checkout oficial de la tienda").font(F.italic(12)).foregroundStyle(Color.ink.opacity(0.55))
                            .frame(maxWidth: .infinity).padding(.top, 8)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 18)
                    .modifier(SummaryPanel())
                }
            }
        }
        .background(Color.cream.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Panel del subtotal: tarjeta de cristal flotante en iOS 26; panel crema con sombra antes.
private struct SummaryPanel: ViewModifier {
    func body(content: Content) -> some View {
        if hasLiquidGlass {
            content.liquidGlass(RoundedRectangle(cornerRadius: 32, style: .continuous)).padding(.horizontal, 12).padding(.bottom, 6)
        } else {
            content.background(UnevenRoundedRectangleCompat().fill(Color.cream).shadow(color: .black.opacity(0.12), radius: 14).ignoresSafeArea(edges: .bottom))
        }
    }
}

/// Rectángulo con solo las esquinas superiores redondeadas (compatible con iOS 16).
struct UnevenRoundedRectangleCompat: Shape {
    var r: CGFloat = 28
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: r, height: r)).cgPath)
    }
}

private struct CartRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    let line: CartLine; let price: Double; let unavailable: Bool
    var body: some View {
        HStack(spacing: 14) {
            Button { router.push(.product(line.productHandle)) } label: {
                RemoteImage(url: line.image, width: 300).frame(width: 86, height: 86).clipShape(RoundedRectangle(cornerRadius: cardRadius))
            }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.title).font(F.regular(14.5)).foregroundStyle(Color.ink).lineLimit(2)
                if !line.variantTitle.isEmpty { Text(line.variantTitle).font(F.small).foregroundStyle(Color.ink.opacity(0.65)) }
                if unavailable { Text("Agotado").font(F.bold(13)).foregroundStyle(Color.saleRed) }
                HStack {
                    QtyStepper(qty: line.qty, small: true) { store.setQty(line.variantId, $0) }
                    Spacer()
                    Text(euros(price * Double(line.qty))).font(F.title).foregroundStyle(Color.ink)
                }.padding(.top, 8)
            }
            Button { withAnimation { store.setQty(line.variantId, 0) } } label: {
                Image(systemName: "trash").foregroundStyle(Color.ink.opacity(0.55)).frame(width: 36, height: 36)
            }.accessibilityLabel("Quitar")
        }
        .padding(.vertical, 14)
    }
}

// MARK: - Perfil

struct ProfileView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @Environment(\.openURL) private var openURL

    var body: some View {
        let alertProducts = store.products.filter { store.alerts.contains($0.handle) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Image("LogoBrown").resizable().scaledToFit().frame(width: 46, height: 46).frame(width: 64, height: 64).background(Circle().fill(Color.sand))
                    VStack(alignment: .leading) {
                        Text("Perfil").font(F.display).foregroundStyle(Color.ink)
                        Text("Tu rincón en Aetheris").font(F.italic(13)).foregroundStyle(Color.ink.opacity(0.65))
                    }
                }.padding(.top, 16).padding(.bottom, 20)

                Text("Compra sin registrarte: el seguimiento de cada pedido te llega por correo electrónico.")
                    .font(F.small).foregroundStyle(Color.ink.opacity(0.6)).padding(.horizontal, 4)

                title("Avisos")
                group {
                    toggle("Productos nuevos", "Cuando la tienda publique algo nuevo", Binding(get: { store.notifyNew }, set: { store.notifyNew = $0; if $0 { Notifier.requestPermission() } }))
                    divider
                    toggle("Reposiciones", "Cuando algo agotado vuelva a estar disponible", Binding(get: { store.notifyRestock }, set: { store.notifyRestock = $0; if $0 { Notifier.requestPermission() } }))
                }
                Text("iOS decide cuándo la app puede revisar la tienda en segundo plano; al abrirla siempre se comprueba.")
                    .font(F.small).foregroundStyle(Color.ink.opacity(0.55)).padding(.top, 8).padding(.horizontal, 4)

                if !alertProducts.isEmpty {
                    title("Te avisaremos de…")
                    group {
                        ForEach(Array(alertProducts.enumerated()), id: \.element.id) { i, p in
                            HStack(spacing: 12) {
                                RemoteImage(url: p.image, width: 200).frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 12))
                                Text(p.title).font(F.regular(14.5)).foregroundStyle(Color.ink).lineLimit(2)
                                Spacer()
                                Button { store.toggleAlert(p.handle) } label: { Image(systemName: "xmark").foregroundStyle(Color.ink.opacity(0.55)).frame(width: 34, height: 34) }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
                            .onTapGesture { router.push(.product(p.handle)) }
                            if i < alertProducts.count - 1 { divider }
                        }
                    }
                }

                title("Ayuda e información")
                group {
                    row("shippingbox.fill", "Envíos") { web("/policies/shipping-policy", "Envíos") }
                    divider
                    row("arrow.uturn.backward", "Devoluciones") { web("/policies/refund-policy", "Devoluciones") }
                    divider
                    row("questionmark.circle", "¿Cómo se usan los melts?") { web("/collections/como-se-usan-los-melts", "Cómo se usan") }
                    divider
                    row("envelope", "Contacto") { web("/pages/contact", "Contacto") }
                    divider
                    row("hand.raised", "Política de privacidad") { web("/policies/privacy-policy", "Privacidad") }
                    divider
                    row("doc.text", "Términos del servicio") { web("/policies/terms-of-service", "Términos") }
                    divider
                    row("safari", "Abrir la web en Safari") { if let u = URL(string: BASE) { openURL(u) } }
                }
                Text("Aetheris+ para iPhone · versión 1.0").font(F.small).foregroundStyle(Color.ink.opacity(0.5)).frame(maxWidth: .infinity).padding(.top, 26)
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .background(Color.cream.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func web(_ path: String, _ t: String) { if let u = URL(string: BASE + path) { router.push(.web(u, t)) } }
    private func title(_ t: String) -> some View { Text(t).font(F.bold(14)).foregroundStyle(Color.brown).padding(.leading, 4).padding(.top, 22).padding(.bottom, 8) }
    private func group<C: View>(@ViewBuilder _ c: () -> C) -> some View { VStack(spacing: 0) { c() }.background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.sand)) }
    private var divider: some View { Rectangle().fill(Color.creamDark).frame(height: 1).padding(.horizontal, 16) }

    private func row(_ icon: String, _ t: String, _ sub: String? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(Color.brown).frame(width: 38, height: 38).background(Circle().fill(Color.creamDark))
                VStack(alignment: .leading) {
                    Text(t).font(F.body)
                    if let sub { Text(sub).font(F.small).opacity(0.6) }
                }
                Spacer()
                Image(systemName: "chevron.right").opacity(0.45)
            }
            .foregroundStyle(Color.ink).padding(.horizontal, 16).padding(.vertical, 13).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func toggle(_ t: String, _ sub: String, _ b: Binding<Bool>) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.badge.fill").foregroundStyle(Color.brown).frame(width: 38, height: 38).background(Circle().fill(Color.creamDark))
            VStack(alignment: .leading) { Text(t).font(F.body); Text(sub).font(F.small).opacity(0.6) }.foregroundStyle(Color.ink)
            Spacer()
            Toggle("", isOn: b).labelsHidden().tint(Color.brown)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

// MARK: - Web interna (pago, cuenta, páginas)

struct WebScreen: View {
    @EnvironmentObject var router: Router
    let url: URL
    let title: String
    @State private var host = ""
    @State private var secure = true
    @State private var progress = 0.0
    @State private var protected = false
    @State private var captured = UIScreen.main.isCaptured

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    if url.path.hasPrefix("/cart/") { Image(systemName: "lock.fill").font(.system(size: 13)).foregroundStyle(Color.brown) }
                    Text(title).font(F.title).foregroundStyle(Color.ink).lineLimit(1)
                }
                // dominio real de la página: una web ajena no puede hacerse pasar por la tienda
                if !host.isEmpty {
                    Text((secure ? "🔒 " : "⚠️ ") + host).font(F.small).foregroundStyle(secure ? Color.ink.opacity(0.6) : Color.saleRed).lineLimit(1).truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.bottom, 8)
            ProgressView(value: progress).tint(Color.brown).opacity(progress > 0 && progress < 1 ? 1 : 0).frame(height: 2)
            ZStack {
                SafeWebView(url: url, inCheckout: url.path.hasPrefix("/cart/"), host: $host, secure: $secure, progress: $progress, protected: $protected)
                // iOS no deja bloquear capturas: si se está grabando la pantalla durante el pago, se oculta el contenido
                if protected && captured {
                    VStack(spacing: 12) {
                        Image(systemName: "eye.slash.fill").font(.system(size: 36))
                        Text("Grabación de pantalla detectada").font(F.title)
                        Text("Por seguridad, el pago se oculta mientras se graba la pantalla.").font(F.small).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(Color.cream).padding(32).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.espresso)
                }
            }
        }
        .background(Color.cream.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in captured = UIScreen.main.isCaptured }
    }
}

struct SafeWebView: UIViewRepresentable {
    let url: URL
    let inCheckout: Bool
    @Binding var host: String
    @Binding var secure: Bool
    @Binding var progress: Double
    @Binding var protected: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()                 // sesión de la tienda persistente
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = false
        cfg.dataDetectorTypes = []
        cfg.allowsInlineMediaPlayback = true
        if #available(iOS 14.0, *) { cfg.defaultWebpagePreferences.allowsContentJavaScript = true }
        if #available(iOS 15.0, *) { cfg.upgradeKnownHostsToHTTPS = true }
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.navigationDelegate = context.coordinator
        w.uiDelegate = context.coordinator
        w.allowsLinkPreview = false
        w.customUserAgent = nil
        w.backgroundColor = UIColor(Color.cream); w.isOpaque = false
        context.coordinator.observe(w)
        w.load(URLRequest(url: url))
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {}

    static func dismantleUIView(_ w: WKWebView, coordinator: Coordinator) { w.stopLoading() }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let parent: SafeWebView
        private var obs: [NSKeyValueObservation] = []
        init(_ p: SafeWebView) { parent = p }

        func observe(_ w: WKWebView) {
            obs.append(w.observe(\.url, options: [.initial, .new]) { [weak self] w, _ in
                let u = w.url
                Task { @MainActor in self?.track(u) }
            })
            obs.append(w.observe(\.estimatedProgress, options: [.new]) { [weak self] w, _ in
                let p = w.estimatedProgress
                Task { @MainActor in self?.parent.progress = p }
            })
        }
        func stop() { obs.removeAll() }

        private func track(_ u: URL?) {
            do {
                guard let u else { return }
                let h = u.host ?? ""
                // data:, blob:, about:... no tienen dominio y podrían imitar la tienda
                self.parent.host = h.isEmpty ? (u.absoluteString == "about:blank" ? "" : "Página sin dominio: no introduzcas datos") : h
                self.parent.secure = u.scheme?.lowercased() == "https" && !h.isEmpty
                self.parent.protected = self.parent.inCheckout || Links.isCheckout(u)
                if self.parent.inCheckout && Links.isOrderConfirmation(u) {
                    Store.shared.clearCart() // pedido completado: se vacía el carrito y se deja ver la confirmación de Shopify
                }
            }
        }

        func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let u = action.request.url else { return decisionHandler(.cancel) }
            // los iframes (pasarelas de pago, 3D Secure) cargan siempre dentro, salvo esquemas bloqueados
            let mainFrame = action.targetFrame?.isMainFrame ?? true
            switch Links.decide(u, inCheckout: parent.inCheckout) {
            case .allowInWebView:
                decisionHandler(.allow)
            case .nativeProduct(let h):
                if mainFrame { decisionHandler(.cancel); Router.shared.push(.product(h)) }
                else { decisionHandler(.allow) }
            case .openExternally:
                // contenido incrustado (iframes: opiniones, mapas, 3D Secure) carga dentro; solo la navegación principal sale
                if !mainFrame && u.scheme?.lowercased() == "https" && !Links.isAccountPage(u) { decisionHandler(.allow); return }
                decisionHandler(.cancel)
                if mainFrame || action.navigationType == .linkActivated { UIApplication.shared.open(u) }
            case .block:
                decisionHandler(.cancel)
            }
        }

        // window.open / target=_blank: se abre en la misma vista (con las mismas reglas)
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if action.targetFrame == nil, let u = action.request.url, Links.decide(u, inCheckout: parent.inCheckout) == .allowInWebView { w.load(URLRequest(url: u)) }
            return nil
        }

        // nada de diálogos que puedan imitar al sistema salvo los estándar de la página
        func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping () -> Void) {
            let a = UIAlertController(title: f.request.url?.host, message: m, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
            UIApplication.shared.topController?.present(a, animated: true) ?? completionHandler()
        }
    }
}

extension UIApplication {
    var topController: UIViewController? {
        var c = connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let p = c?.presentedViewController { c = p }
        return c
    }
}
