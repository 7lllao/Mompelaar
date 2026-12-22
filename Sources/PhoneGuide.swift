// --- Module Summary ---
// What: Help with the phone in three steps: make this Mac reachable, choose a port and connect, pair the phone.
// Connects to: IntroPages.swift (buttons and order), PhoneSettings.swift, PhoneService.swift, Tailscale.swift, PhoneTab.swift.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B32; each step checks by itself whether it is done, so nobody has to know what Tailscale calls things.
import CoreImage.CIFilterBuiltins
import SwiftUI

struct PhoneLinkStep: View {
    @ObservedObject var phone: PhoneSettings
    private let clock = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Your phone has to find this Mac, also when you are not at home. Tailscale does that: a free app that connects your own devices, and nobody else."))
            Picker("", selection: $phone.useTailscale) {
                Text(L("Tailscale (recommended)")).tag(true)
                Text(L("My own address, I have a web server")).tag(false)
            }.pickerStyle(.radioGroup).labelsHidden()
            Divider()
            if phone.useTailscale { checks } else { PhoneAddressField(phone: phone) }
        }
        .onAppear { phone.look() }
        .onReceive(clock) { _ in phone.look() }
    }
    private var checks: some View {
        VStack(alignment: .leading, spacing: 14) {
            CheckRow(name: "Tailscale is on this Mac", reason: "Download it, open it and follow its steps.", done: phone.readiness.installed,
                     button: "Download…") { phone.open(Tailscale.download) }
            CheckRow(name: "You are signed in", reason: "No account yet? You make one for free while signing in.", done: phone.readiness.connected,
                     button: "Open Tailscale") { phone.openTailscale() }
            CheckRow(name: "Secure addresses are allowed",
                     reason: "Phones only allow the microphone on a secure address. On the Tailscale page, look under HTTPS Certificates and choose Enable HTTPS. The name of this Mac then appears in a public list.",
                     done: phone.readiness.secure, button: "Open this setting…") { phone.open(Tailscale.secureSetting) }
            Note(L("This page checks by itself. You can continue when all three are green."))
            PrivateDNSNote()
        }
    }
}
struct PhoneAddressField: View {
    @ObservedObject var phone: PhoneSettings
    var body: some View {
        TextField(L("Domain or IP address"), text: $phone.address, prompt: Text("https://dictate.example.com"))
        if let address = PhoneAddress.tidy(phone.address), !address.isEmpty, !PhoneAddress.allowsMicrophone(address) {
            Text(L("Phones refuse the microphone on an address without https.")).foregroundStyle(.orange)
        }
        Note(L("For your own web server. It has to offer https and pass everything on to the port of this app on this Mac."))
        Note(L("With your own domain in public DNS, Private DNS on your phone can stay on."))
    }
}
struct PhonePortStep: View {
    @ObservedObject var phone: PhoneSettings
    @ObservedObject var service: PhoneService
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("On this Mac the app listens on a number, the port. The number below is free, so you can simply continue."))
            Picker("", selection: $phone.fromCommand) {
                Text(L("Fixed number")).tag(false)
                Text(L("Ask a command")).tag(true)
            }.pickerStyle(.radioGroup).labelsHidden()
            PhonePortField(phone: phone).textFieldStyle(.roundedBorder)
            switch service.state {
            case .starting: HStack { ProgressView().controlSize(.small); Text(L("Connecting… The first time this can take half a minute.")).foregroundStyle(.secondary) }
            case .problem(let message, let link):
                Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                if let link = link { Button(L("Open the Tailscale page…")) { phone.open(link) } }
            case .on, .off: EmptyView()
            }
            Problem(text: phone.problem)
        }.onAppear { phone.suggestPort() }
    }
}
struct PhonePortField: View {
    @ObservedObject var phone: PhoneSettings
    var body: some View {
        if phone.fromCommand {
            TextField(L("Command"), text: $phone.command, prompt: Text("my-port-manager reserve dictation"), axis: .vertical).lineLimit(1...4).font(.body.monospaced())
            Note(L("Runs when the phone is switched on, with your own rights, like in Terminal. Only paste a command you trust. It has to print a port number."))
        } else {
            TextField(L("Number"), text: $phone.port)
            Note(L("Only change this if another program already uses the number."))
        }
    }
}
struct PhonePairStep: View {
    @ObservedObject var phone: PhoneSettings
    @ObservedObject var service: PhoneService
    @State private var helping = false
    var body: some View {
        if case .on(_, let address?) = service.state {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 18) {
                    if let code = Self.code(address) { Image(nsImage: code).interpolation(.none).resizable().frame(width: 132, height: 132) }
                    VStack(alignment: .leading, spacing: 9) {
                        if phone.useTailscale { NumberedStep(1, L("Put Tailscale on your phone, sign in with the same account and switch it on.")) }
                        NumberedStep(phone.useTailscale ? 2 : 1, L("Scan this code with the camera of your phone and open the page."))
                        NumberedStep(phone.useTailscale ? 3 : 2, L("Enter the key below on that page, once."))
                    }
                }
                row(L("Address"), Text(address), button: "Copy") { phone.copy(address) }
                if let key = phone.key { row(L("Key"), Text(key).font(.body.monospaced()), button: "Copy") { phone.copy(key) } }
                else { row(L("Key"), Text("····"), button: "Show key") { phone.showKey() } }
                HStack(spacing: 8) {
                    if service.phoneSeen { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green); Text(L("Your phone is connected.")) }
                    else { ProgressView().controlSize(.small); Text(L("Waiting for your phone…")).foregroundStyle(.secondary) }
                    Spacer()
                    if phone.useTailscale {
                        Button(steady: "Page does not open?") { helping = true }
                            .popover(isPresented: $helping, arrowEdge: .top) { PhoneHelp().frame(width: 380).padding(18) }
                    }
                }
            }
        }
    }
    private func row(_ name: String, _ value: Text, button: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(name).frame(width: 58, alignment: .leading)
            value.textSelection(.enabled).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(steady: button, among: ["Copy", "Show key"], action: action)
        }
    }
    /// Holds the address only, never the key.
    private static func code(_ address: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(address.utf8)
        guard let output = filter.outputImage else { return nil }
        let picture = NSCIImageRep(ciImage: output.transformed(by: CGAffineTransform(scaleX: 8, y: 8)))
        let image = NSImage(size: picture.size)
        image.addRepresentation(picture)
        return image
    }
}
/// The name of this Mac only exists inside Tailscale. A phone that looks names up elsewhere cannot find it, although Tailscale is on.
struct PhoneHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Does your phone say that the site can't be reached?")).fontWeight(.semibold)
            Text(L("Then it cannot look up the name of this Mac. Only Tailscale knows that name. Do these steps on your phone and reload the page after each one."))
                .fixedSize(horizontal: false, vertical: true)
            NumberedStep(1, L("Check that Tailscale is switched on, with the same account as on this Mac."))
            NumberedStep(2, L("In the Tailscale app, open the DNS settings and switch on Use Tailscale DNS."))
            NumberedStep(3, L("Android: search the settings of your phone for Private DNS and choose Off. With a provider of your own there, the phone skips Tailscale."))
            NumberedStep(4, L("Chrome: under Settings, Privacy and security, switch off Use secure DNS."))
            NumberedStep(5, L("Switch Tailscale off and on again on your phone."))
            Text(L("Do you want to keep Private DNS? Then the only other way is a web server of your own, with your own domain. Choose My own address in this app."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
/// Shown where someone chooses between Tailscale and an own address, because it decides which of the two can work.
struct PrivateDNSNote: View {
    var body: some View {
        Note(L("Do you use Private DNS on Android with a provider of your own? Then your phone cannot find the Tailscale address. Switch Private DNS off, or use your own address."))
    }
}
private struct NumberedStep: View {
    let number: Int, text: String
    init(_ number: Int, _ text: String) { self.number = number; self.text = text }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) { Text("\(number).").monospacedDigit(); Text(text).fixedSize(horizontal: false, vertical: true) }
    }
}
