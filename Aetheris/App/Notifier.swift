import Foundation
import UserNotifications
import BackgroundTasks
import ImageIO
import UniformTypeIdentifiers

/// Avisos de novedades, reposiciones y "avísame cuando vuelva".
/// iOS decide cuándo deja revisar en segundo plano; además se revisa siempre al abrir la app.
enum Notifier {
    static let taskId = "es.byaetheris.moderna.refresh"
    private static let d = UserDefaults.standard

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            schedule()
            let work = Task { await check(); task.setTaskCompleted(success: true) }
            task.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: taskId)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    /// Al volver a la app: revisa si la última comprobación tiene más de 5 minutos.
    static func checkIfStale() async {
        if Date().timeIntervalSince1970 - d.double(forKey: "n_last_check") > 300 { await check() }
    }

    /// Revisión ligera: pregunta "¿ha cambiado algo?" (ETag). Si no, 304 vacío.
    static func check() async {
        let now = Date().timeIntervalSince1970
        let first = d.object(forKey: "n_ids") == nil
        let force = first || now - d.double(forKey: "n_last_full") > 6 * 3600
        guard let r = try? await Api.get("/products.json?limit=250", etag: force ? nil : d.string(forKey: "n_etag")) else { return }
        d.set(now, forKey: "n_last_check")
        guard r.code == 200, let data = r.data, let list = try? HTML.parseProducts(data), !list.isEmpty else { return }

        // 1) productos concretos que el usuario pidió (siempre)
        let alerts = await MainActor.run { Store.shared.alerts }
        let mine = list.filter { alerts.contains($0.handle) && $0.available }
        for p in mine { await notify(p, title: "🔔 ¡Ya puedes comprarlo!") }
        if !mine.isEmpty { await MainActor.run { Store.shared.removeAlerts(Set(mine.map(\.handle))) } }

        if !first {
            let known = Set(d.stringArray(forKey: "n_ids") ?? [])
            let soldOut = Set(d.stringArray(forKey: "n_soldout") ?? [])
            let added = list.filter { !known.contains(String($0.id)) && $0.available }
            let restocked = list.filter { soldOut.contains(String($0.id)) && $0.available && !alerts.contains($0.handle) }
            let (wantNew, wantRestock) = await MainActor.run { (Store.shared.notifyNew, Store.shared.notifyRestock) }
            if wantNew { await notifyGroup(added, title: "✨ Nuevo en Aetheris", many: "✨ %d productos nuevos") }
            if wantRestock { await notifyGroup(restocked, title: "🔥 ¡De nuevo disponible!", many: "🔥 %d productos vuelven a estar disponibles") }
        }
        d.set(list.map { String($0.id) }, forKey: "n_ids")
        d.set(list.filter { !$0.available }.map { String($0.id) }, forKey: "n_soldout")
        d.set(r.etag, forKey: "n_etag")
        d.set(now, forKey: "n_last_full")
    }

    private static func notifyGroup(_ list: [Product], title: String, many: String) async {
        guard !list.isEmpty else { return }
        if list.count <= 3 { for p in list { await notify(p, title: title) }; return }
        let c = UNMutableNotificationContent()
        c.title = String(format: many, list.count)
        c.body = list.prefix(4).map(\.title).joined(separator: ", ") + (list.count > 4 ? "…" : "")
        c.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "grupo-\(title.hashValue)", content: c, trigger: nil))
    }

    private static func notify(_ p: Product, title: String) async {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = "\(p.title) · \(euros(p.minPrice))"
        c.sound = .default
        c.userInfo = ["product": p.handle]
        if let a = await attachment(for: p) { c.attachments = [a] }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "p-\(p.id)", content: c, trigger: nil))
    }

    /// Foto del producto: solo https, tamaño limitado y reducida al decodificar.
    private static func attachment(for p: Product) async -> UNNotificationAttachment? {
        guard let url = img(p.image, 720),
              let res = try? await Api.session.data(from: url) else { return nil }
        let data = res.0
        guard data.count <= 6 * 1024 * 1024,
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: 1080,
                                                                   kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
        else { return nil }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("aviso-\(p.id).jpg")
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return try? UNNotificationAttachment(identifier: "img", url: out)
    }
}
