import SwiftUI

// MARK: - Bloque de cuenta en Perfil

struct AccountSection: View {
    @EnvironmentObject var account: AccountStore
    @EnvironmentObject var router: Router

    var body: some View {
        if account.signedIn {
            let c = account.customer
            let name = c?.fullName ?? "Mi cuenta"
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased().ifEmpty("A"))
                        .font(F.bold(20)).foregroundStyle(Color.cream).frame(width: 46, height: 46).background(Circle().fill(Color.brown))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hola, \(name.split(separator: " ").first.map(String.init) ?? name)").font(F.title).foregroundStyle(Color.ink).lineLimit(1)
                        if let e = c?.email, !e.isEmpty { Text(e).font(F.small).foregroundStyle(Color.ink.opacity(0.65)).lineLimit(1) }
                    }
                    Spacer()
                    if c == nil { ProgressView().tint(Color.brown) }
                }.padding(16)
                AccountDivider()
                AccountRow(icon: "bag", title: "Mis pedidos", sub: c.map { $0.orders.count }.flatMap { $0 == 0 ? nil : ($0 == 1 ? "1 pedido" : "\($0) pedidos") }) { router.push(.orders) }
                AccountDivider()
                AccountRow(icon: "house", title: "Direcciones", sub: c.map { $0.addresses.count }.flatMap { $0 == 0 ? nil : ($0 == 1 ? "1 dirección" : "\($0) direcciones") }) { router.push(.addresses) }
                AccountDivider()
                AccountRow(icon: "person.text.rectangle", title: "Datos personales") { router.push(.personal) }
            }
            .background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.sand))
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text("Tu cuenta Aetheris").font(F.title).foregroundStyle(Color.ink)
                Text("Inicia sesión con tu correo para ver tus pedidos, guardar direcciones y pagar más rápido. Te enviaremos un código, sin contraseñas.")
                    .font(F.small).foregroundStyle(Color.ink.opacity(0.7)).padding(.top, 4)
                Group {
                    if account.busy { ProgressView().tint(Color.brown).frame(maxWidth: .infinity, minHeight: 54) }
                    else { PillButton(text: "Iniciar sesión o crear cuenta", icon: "person.crop.circle") { account.signIn() } }
                }.padding(.top, 14)
                Text("También puedes comprar sin cuenta.").font(F.italic(13)).foregroundStyle(Color.ink.opacity(0.55))
                    .frame(maxWidth: .infinity).padding(.top, 8)
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.sand))
        }
    }
}

private extension String { func ifEmpty(_ s: String) -> String { isEmpty ? s : self } }

struct AccountDivider: View { var body: some View { Rectangle().fill(Color.creamDark).frame(height: 1).padding(.horizontal, 16) } }

struct AccountRow: View {
    let icon: String
    let title: String
    var sub: String? = nil
    var color: Color = .ink
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(color == .ink ? Color.brown : color).frame(width: 38, height: 38).background(Circle().fill(Color.creamDark))
                VStack(alignment: .leading) {
                    Text(title).font(F.body).foregroundStyle(color)
                    if let sub { Text(sub).font(F.small).foregroundStyle(Color.ink.opacity(0.6)) }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color.ink.opacity(0.45))
            }
            .padding(.horizontal, 16).padding(.vertical, 13).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// Muestra el contenido solo con sesión; si se cierra, vuelve atrás.
private struct SignedIn<Content: View>: View {
    @EnvironmentObject var account: AccountStore
    @EnvironmentObject var router: Router
    @ViewBuilder let content: (Customer) -> Content
    var body: some View {
        Group {
            if let c = account.customer { content(c) }
            else { ProgressView().tint(Color.brown).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(Color.cream.ignoresSafeArea())
        .onChange(of: account.signedIn) { s in if !s { router.back() } }
    }
}

private func statusPill(_ o: CustomerOrder) -> some View {
    let s = o.status
    let color: Color = s.tone == 1 ? .okGreen : (s.tone == 2 ? .saleRed : .brown)
    return Text(s.text).font(F.bold(12.5)).foregroundStyle(color)
        .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(color.opacity(0.12)))
}

// MARK: - Pedidos

struct OrdersView: View {
    @EnvironmentObject var account: AccountStore
    @EnvironmentObject var router: Router
    var body: some View {
        SignedIn { c in
            if c.orders.isEmpty {
                EmptyStateView(icon: "bag", title: "Aún no tienes pedidos", text: "Cuando compres con esta cuenta, tus pedidos aparecerán aquí.", action: "Ir a la tienda") { router.go(.home) }
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 30)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(c.orders) { o in
                            Button { router.push(.order(o.id)) } label: { OrderCard(order: o) }.buttonStyle(PressStyle())
                        }
                    }.padding(.horizontal, 20).padding(.vertical, 8)
                }
                .refreshable { await account.reload() }
            }
        }
        .navigationTitle("Mis pedidos").navigationBarTitleDisplayMode(.inline)
        .task { await account.reload() }
    }
}

private struct OrderCard: View {
    let order: CustomerOrder
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pedido \(order.name)").font(F.title).foregroundStyle(Color.ink)
                    Text(order.dateText).font(F.small).foregroundStyle(Color.ink.opacity(0.6))
                }
                Spacer()
                statusPill(order)
            }
            HStack(spacing: 8) {
                ForEach(Array(order.lines.prefix(4).enumerated()), id: \.offset) { _, l in
                    RemoteImage(url: l.image, width: 200).frame(width: 52, height: 52).background(Color.cream).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if order.lines.count > 4 { Text("+\(order.lines.count - 4)").font(F.small).foregroundStyle(Color.ink.opacity(0.6)) }
                Spacer()
                Text(order.total.text).font(F.title).foregroundStyle(Color.ink)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.sand))
    }
}

struct OrderView: View {
    let id: String
    @Environment(\.openURL) private var openURL
    var body: some View {
        SignedIn { c in
            if let o = c.orders.first(where: { $0.id == id }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack { Text(o.dateText).font(F.body).foregroundStyle(Color.ink.opacity(0.7)); Spacer(); statusPill(o) }
                        if let u = URL(string: o.statusURL), u.scheme == "https" {
                            PillButton(text: "Seguimiento del pedido", icon: "shippingbox") { openURL(u) }.padding(.top, 16)
                        }
                        Text("Productos").font(F.bold(14)).foregroundStyle(Color.brown).padding(.top, 20).padding(.bottom, 6)
                        ForEach(Array(o.lines.enumerated()), id: \.offset) { _, l in
                            HStack(spacing: 12) {
                                RemoteImage(url: l.image, width: 240).frame(width: 64, height: 64).background(Color.sand).clipShape(RoundedRectangle(cornerRadius: 12))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(l.name).font(F.regular(15)).foregroundStyle(Color.ink).lineLimit(2)
                                    Text("Cantidad: \(l.qty)").font(F.small).foregroundStyle(Color.ink.opacity(0.6))
                                }
                                Spacer()
                                Text(l.total?.text ?? "").font(F.regular(15)).foregroundStyle(Color.ink)
                            }.padding(.vertical, 8)
                        }
                        VStack(spacing: 6) {
                            if let s = o.subtotal { totalRow("Subtotal", s.text) }
                            if let s = o.shipping { totalRow("Envío", s.amount == 0 ? "Gratis" : s.text) }
                            totalRow("Total", o.total.text, big: true).padding(.top, 4)
                        }
                        .padding(16).background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.sand)).padding(.top, 10)
                        if !o.shippingAddress.isEmpty {
                            Text("Dirección de envío").font(F.bold(14)).foregroundStyle(Color.brown).padding(.top, 20).padding(.bottom, 6)
                            Text(o.shippingAddress.joined(separator: "\n")).font(F.body).foregroundStyle(Color.ink.opacity(0.8))
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 8).padding(.bottom, 30)
                }
                .navigationTitle("Pedido \(o.name)")
            } else {
                EmptyStateView(icon: "doc.text.magnifyingglass", title: "Pedido no encontrado", text: "Puede que pertenezca a otra cuenta.")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func totalRow(_ l: String, _ v: String, big: Bool = false) -> some View {
        HStack { Text(l); Spacer(); Text(v) }.font(big ? F.title : F.body).foregroundStyle(Color.ink)
    }
}

// MARK: - Direcciones

struct AddressesView: View {
    @EnvironmentObject var router: Router
    var body: some View {
        SignedIn { c in
            if c.addresses.isEmpty {
                EmptyStateView(icon: "house", title: "Sin direcciones guardadas", text: "Guarda tu dirección y el pago se rellenará solo.", action: "Añadir dirección") { router.push(.address("new")) }
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 30)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(c.addresses) { a in
                            Button { router.push(.address(a.id)) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(a.formatted.first ?? "Dirección").font(F.title).foregroundStyle(Color.ink)
                                        Spacer()
                                        if a.id == c.defaultAddressId {
                                            Text("Principal").font(F.bold(12)).foregroundStyle(Color.cream).padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(Color.brown))
                                        }
                                        Image(systemName: "pencil").foregroundStyle(Color.ink.opacity(0.5))
                                    }
                                    Text(a.formatted.dropFirst().joined(separator: "\n")).font(F.small).foregroundStyle(Color.ink.opacity(0.75))
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                                .background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.sand))
                            }.buttonStyle(PressStyle())
                        }
                    }.padding(.horizontal, 20).padding(.vertical, 8)
                }
            }
        }
        .navigationTitle("Direcciones").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button { router.push(.address("new")) } label: { Image(systemName: "plus") }.tint(Color.brown) } }
    }
}

struct AddressEditView: View {
    let id: String
    @EnvironmentObject var account: AccountStore
    @EnvironmentObject var router: Router
    @State private var a = CustomerAddress(id: "")
    @State private var makeDefault = false
    @State private var loaded = false
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDelete = false

    var body: some View {
        SignedIn { c in
            let foreign = !a.id.isEmpty && !a.countryCode.isEmpty && a.countryCode != "ES"
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if foreign {
                        Text("Esta dirección es de fuera de España; aquí solo se pueden editar direcciones españolas.")
                            .font(F.small).foregroundStyle(Color.saleRed).padding(.bottom, 10)
                    }
                    HStack(spacing: 10) { field("Nombre", $a.firstName); field("Apellidos", $a.lastName) }
                    field("Dirección", $a.address1)
                    field("Piso, puerta… (opcional)", $a.address2)
                    HStack(spacing: 10) {
                        field("Código postal", Binding(get: { a.zip }, set: { a.zip = String($0.filter(\.isNumber).prefix(5)) }), keyboard: .numberPad)
                        field("Ciudad", $a.city)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Provincia").font(F.bold(12.5)).foregroundStyle(Color.ink.opacity(0.7)).padding(.leading, 6)
                        Menu {
                            ForEach(provincias, id: \.code) { p in Button(p.name) { a.zoneCode = p.code } }
                        } label: {
                            HStack {
                                Text(provincias.first { $0.code == a.zoneCode }?.name ?? "Elige provincia")
                                    .foregroundStyle(a.zoneCode.isEmpty ? Color.ink.opacity(0.45) : Color.ink)
                                Spacer(); Image(systemName: "chevron.down").foregroundStyle(Color.ink.opacity(0.6))
                            }
                            .font(F.body).padding(.horizontal, 18).frame(height: 50).background(Capsule().fill(Color.sand))
                        }
                    }.padding(.vertical, 6)
                    field("Teléfono (opcional)", $a.phone, keyboard: .phonePad)
                    Toggle("Usar como dirección principal", isOn: $makeDefault).font(F.body).foregroundStyle(Color.ink).tint(Color.brown).padding(.vertical, 10)
                    if let error { Text(error).font(F.small).foregroundStyle(Color.saleRed).padding(.vertical, 6) }
                    let valid = !a.firstName.trimmingCharacters(in: .whitespaces).isEmpty && !a.address1.trimmingCharacters(in: .whitespaces).isEmpty
                        && a.zip.count == 5 && !a.city.trimmingCharacters(in: .whitespaces).isEmpty && !a.zoneCode.isEmpty && !foreign
                    Group {
                        if saving { ProgressView().tint(Color.brown).frame(maxWidth: .infinity, minHeight: 54) }
                        else {
                            PillButton(text: "Guardar dirección", enabled: valid) {
                                saving = true; error = nil
                                var addr = a; addr.countryCode = "ES"
                                Task {
                                    let e = await account.save(address: addr, makeDefault: makeDefault)
                                    saving = false
                                    if let e { error = e } else { router.back() }
                                }
                            }
                        }
                    }.padding(.top, 12)
                }
                .padding(.horizontal, 20).padding(.vertical, 8).padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                guard !loaded else { return }; loaded = true
                if let o = c.addresses.first(where: { $0.id == id }) { a = o; makeDefault = o.id == c.defaultAddressId; if !provincias.contains(where: { $0.code == o.zoneCode }) { a.zoneCode = "" } }
                else { a.firstName = c.firstName; a.lastName = c.lastName; makeDefault = c.addresses.isEmpty }
            }
        }
        .navigationTitle(id == "new" ? "Nueva dirección" : "Editar dirección").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if id != "new" {
                ToolbarItem(placement: .navigationBarTrailing) { Button { confirmDelete = true } label: { Image(systemName: "trash") }.tint(Color.saleRed) }
            }
        }
        .confirmationDialog("¿Borrar esta dirección?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { Task { if let e = await account.delete(address: id) { error = e } else { router.back() } } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func field(_ label: String, _ b: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(F.bold(12.5)).foregroundStyle(Color.ink.opacity(0.7)).padding(.leading, 6)
            TextField("", text: Binding(get: { b.wrappedValue }, set: { b.wrappedValue = String($0.prefix(120)) }))
                .keyboardType(keyboard).font(F.body).foregroundStyle(Color.ink).tint(Color.brown)
                .padding(.horizontal, 18).frame(minHeight: 50).background(Capsule().fill(Color.sand))
        }.padding(.vertical, 6)
    }
}

// MARK: - Datos personales y cuenta

struct PersonalView: View {
    @EnvironmentObject var account: AccountStore
    @State private var first = ""
    @State private var last = ""
    @State private var loaded = false
    @State private var saving = false
    @State private var info: String?
    @State private var confirmDelete = false
    @State private var deleting = false

    var body: some View {
        SignedIn { c in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) { field("Nombre", $first); field("Apellidos", $last) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Correo electrónico").font(F.bold(12.5)).foregroundStyle(Color.ink.opacity(0.7)).padding(.leading, 6)
                        Text(c.email).font(F.body).foregroundStyle(Color.ink.opacity(0.7)).padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                            .overlay(Capsule().stroke(Color.creamDark, lineWidth: 1))
                        Text("Es el correo con el que inicias sesión.").font(F.small).foregroundStyle(Color.ink.opacity(0.55)).padding(.leading, 6)
                    }.padding(.vertical, 6)
                    if let info { Text(info).font(F.small).foregroundStyle(Color.brown).padding(.vertical, 6) }
                    Group {
                        if saving { ProgressView().tint(Color.brown).frame(maxWidth: .infinity, minHeight: 54) }
                        else {
                            PillButton(text: "Guardar cambios", enabled: !first.trimmingCharacters(in: .whitespaces).isEmpty && (first != c.firstName || last != c.lastName)) {
                                saving = true
                                Task { info = await account.updateName(first: first, last: last) ?? "Cambios guardados"; saving = false }
                            }
                        }
                    }.padding(.top, 10)

                    VStack(spacing: 0) {
                        AccountRow(icon: "rectangle.portrait.and.arrow.right", title: "Cerrar sesión") { account.signOut() }
                        AccountDivider()
                        AccountRow(icon: "trash", title: "Eliminar cuenta", sub: "Borra tu cuenta y tus datos de la tienda", color: .saleRed) { confirmDelete = true }
                    }
                    .background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.sand)).padding(.top, 30)
                    if deleting { ProgressView("Eliminando…").tint(Color.brown).frame(maxWidth: .infinity).padding(.top, 16) }
                }
                .padding(.horizontal, 20).padding(.vertical, 8).padding(.bottom, 30)
            }
            .onAppear { if !loaded { loaded = true; first = c.firstName; last = c.lastName } }
        }
        .navigationTitle("Datos personales").navigationBarTitleDisplayMode(.inline)
        .alert("¿Eliminar tu cuenta?", isPresented: $confirmDelete) {
            Button("Eliminar", role: .destructive) {
                deleting = true
                Task { let e = await account.deleteAccount(); deleting = false; if let e { info = e } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borrarán tu cuenta, tus direcciones y tus datos personales de la tienda Aetheris. Los pedidos ya realizados se conservan de forma anónima solo por obligación legal (facturación). No se puede deshacer.")
        }
    }

    private func field(_ label: String, _ b: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(F.bold(12.5)).foregroundStyle(Color.ink.opacity(0.7)).padding(.leading, 6)
            TextField("", text: b).font(F.body).foregroundStyle(Color.ink).tint(Color.brown)
                .padding(.horizontal, 18).frame(minHeight: 50).background(Capsule().fill(Color.sand))
        }.padding(.vertical, 6)
    }
}
